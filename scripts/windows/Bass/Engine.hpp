#pragma once
#include <algorithm>
#include <array>
#include "Gains.hpp"
#include <cmath>
#include <cstdint>
#include <cstring>
#include <fcntl.h>
#include <random>
#include <string>
#include "Bank.hpp"

// One draw per audible onset, independent of velocity layer and event order.
struct Rotation {
    std::array<int,4> ids{{0,1,2,3}};
    int next=4, previous=-1;
    std::array<unsigned,128> previousByKey{};
    std::mt19937 rng;
    uint64_t stamp=UINT64_MAX;

    void reset(int program,uint32_t instance) {
        for(unsigned i=0;i<4;++i)ids[i]=(i+instance)%4;
        next=4;
        previous=-1;
        previousByKey.fill(0);
        rng.seed(0x42525234u + uint32_t(program)*0x9e3779b9u + instance/4);
        stamp=UINT64_MAX;
    }
    int pick(uint64_t frame,int key,unsigned avoid) {
        if (stamp!=frame) {
            // Refill early only if a changing chord would otherwise force a
            // repeated take for a returning key. Consecutive attacks always
            // differ, even if all four IDs occur in the chord's history.
            avoid |= previousByKey[key];
            const unsigned last=previous<0 ? 0u : 1u<<previous;
            avoid |= last;
            if (avoid==15) avoid=last;
            auto allowed=[&](int i){return !(avoid & (1u<<i));};
            auto it=std::find_if(ids.begin()+next,ids.end(),allowed);
            if (it==ids.end()) {
                std::shuffle(ids.begin(),ids.end(),rng);
                next=0;
                it=std::find_if(ids.begin(),ids.end(),allowed);
            }
            std::iter_swap(ids.begin()+next,it);
            previous=ids[next++];
            stamp=frame;
        }
        previousByKey[key]=1u<<previous;
        return previous;
    }
};

struct Sample {
    const int16_t* wave=nullptr;
    uint32_t rate=0, root=0, begin=0, end=0, size=0, releaseUs=0;
};
struct Voice {
    const Sample* sample=nullptr;
    double cursor=0,step=1;
    float gain=0,env=1,fall=0,rise=0;
    int key=0,ch=0,id=-1;
    uint32_t remaining=0;
    uint64_t order=0;
    bool ending=false;
};

struct Engine {
    std::array<std::array<std::array<Sample,4>,128>,3> sounds{};
    std::array<Voice,128> voices{};
    Rotation rotation;
    uint64_t clock=0,serial=0;
    int program=-1,medium=64,hard=81;
    double rate=44100;
    float gain=1,attackStep=0;
    // Expression in the host remains independent from this shallow attack curve.
    float amplitude(float v)const{
        constexpr float velocity[]={0.f,.14f,.29f,.43f,.57f,.71f,.86f,1.f};
        constexpr float level[]={0.f,.845f,.88f,.916f,.954f,.993f,1.034f,1.077f};
        if(!(v>0.f))return 0.f;
        for(int i=1;i<8;++i)if(v<=velocity[i]){
            const auto frac=(v-velocity[i-1])/(velocity[i]-velocity[i-1]);
            return level[i-1]+frac*(level[i]-level[i-1]);
        }
        return level[7];
    }
    uint32_t tailUs=0;
    void* mapping=nullptr;
    size_t length=0;

    const uint32_t instance;
    explicit Engine(uint32_t number=0):instance(number){}
    Engine(const Engine&)=delete;
    Engine& operator=(const Engine&)=delete;
    ~Engine(){if(mapping!=nullptr)UnmapViewOfFile(mapping);}

    bool load(const std::wstring& file,int mode,int low=64,int high=81,float level=.76f,
              const uint32_t (*index)[9]=nullptr,size_t indexed=0) {
        if(mapping!=nullptr){flush();return program==mode && program>=0;}
        if(mode!=8)return false;
        mapping=mapBank(file,length,12,512*1024*1024);
        if(mapping==nullptr)return false;
        auto data=static_cast<const uint8_t*>(mapping);
        uint32_t head[3];
        std::memcpy(head,data,sizeof head);
        const unsigned layers=3;
        if(head[0]!=0x52524234||head[1]!=unsigned(mode)||head[2]>128*layers*4||!head[2])return false;
        if(index && head[2]!=indexed)return false;
        size_t pos=sizeof head;
        for(unsigned j=0;j<head[2];++j){
            uint32_t a[9];
            if(length-pos<sizeof a)return false;
            // Optional table from the signed executable. The PCM file is identical
            // to the ordinary build. Check lengths and offsets on both paths.
            if(index)std::memcpy(a,index[j],sizeof a);
            else std::memcpy(a,data+pos,sizeof a);
            pos+=sizeof a;
            const auto [layer,key,take,sr,root,begin,end,size,us]=a;
            if(layer>=layers||key<28||key>67||!end||take>3||sr<400||sr>384000||root>127||
               end>size||begin>end||(end && end-begin<8)||size<16||size>2000000||
               us>10000000||length-pos<size_t(size)*2)return false;
            auto& sample=sounds[layer][key][take];
            if(sample.wave)return false;
            sample={reinterpret_cast<const int16_t*>(data+pos),sr,root,begin,end,size,
                    std::max(us,3000u)};
            tailUs=std::max(tailUs,sample.releaseUs);
            pos+=size_t(size)*2;
        }
        if(pos!=length)return false;
        for(unsigned layer=0;layer<layers;++layer)
            for(unsigned key=0;key<128;++key)
                for(auto& sample:sounds[layer][key])
                    if(bool(sample.wave)!=bool(sounds[0][key][0].wave))return false;
        program=mode;
        medium=low;
        hard=high;
        gain=level;
        setup(rate);
        return true;
    }
    void setup(double sampleRate){
        rate=sampleRate;
        attackStep=float(1./(.001*rate));
        flush();
    }
    void flush(){
        for(auto& v:voices)v=Voice{};
        serial=clock=0;
        rotation.reset(program,instance);
    }
    int layer(int velocity)const{return int(velocity>=medium)+int(velocity>=hard);}
    unsigned history(int key)const{
        return key>=0 && key<128 ? rotation.previousByKey[key] : 0;
    }
    int start(int key,int channel,int id,float velocity,float tuning,unsigned avoid=0){
        if(key<28||key>67||!std::isfinite(velocity)||velocity<=0||program<0)return -1;
        velocity=std::min(velocity,1.f);
        const int level=layer(std::max(1,int(std::round(velocity*127.f))));
        auto& takes=sounds[level][key];
        if(!takes[0].wave)return -1;
        Voice* slot=nullptr;
        for(auto& v:voices){
            if(!v.sample){slot=&v;break;}
            if(v.ending && (!slot||v.env<slot->env))slot=&v;
        }
        // Avoid hard cuts of active voices under pathological event loads.
        if(!slot || (slot->sample && slot->env>.001f))return -1;
        const int pick=rotation.pick(clock,key,avoid);
        const auto& sample=takes[pick];
        auto& v=*slot;
        v=Voice{};
        v.sample=&sample;v.key=key;v.ch=channel;v.id=id;v.order=++serial;
        const double cents=std::isfinite(tuning)?std::clamp(tuning,-1200.f,1200.f):0.f;
        v.step=sample.rate/rate*std::exp2((key-int(sample.root)+cents/100.)/12.);
        v.gain=amplitude(velocity)*noteGains[level][key-28][pick]*gain/32768.f;
        v.remaining=uint32_t(std::ceil(sample.releaseUs*rate*1.e-6));
        // Vary the pressure fall within the original release budget.
        constexpr float bassRelease[]={1.21f,1.04f,1.38f,1.12f};
        const float decay=bassRelease[pick];
        v.fall=float(std::exp(-9.226*decay/v.remaining));
        return pick;
    }
    void stop(int key,int channel,int id){
        Voice* slot=nullptr;
        for(auto& v:voices)
            if(v.sample&&!v.ending&&v.ch==channel&&(id>=0?v.id==id:key==v.key)&&
               (!slot||v.order<slot->order))slot=&v;
        if(slot){
            slot->ending=true;
        }
    }
    void releaseAll(){
        for(auto& v:voices)if(v.sample)v.ending=true;
    }
    void render(float* left,float* right,int count){
        if(count<=0)return;
        std::fill_n(left,count,0.f);
        for(auto& v:voices)if(v.sample){
            const Sample& z=*v.sample;
            for(int j=0;j<count;++j){
                if(z.end && v.cursor>=z.end)
                    v.cursor=z.begin+std::fmod(v.cursor-z.begin,double(z.end-z.begin));
                const auto i=size_t(v.cursor);
                if(i>=z.size){v.sample=nullptr;break;}
                const size_t k=z.end&&i+1>=z.end?z.begin:std::min(i+1,size_t(z.size-1));
                float x=z.wave[i]+float(v.cursor-i)*(z.wave[k]-z.wave[i]);
                float amp=v.gain*v.env*v.rise;
                left[j]+=x*amp;
                v.cursor+=v.step;
                v.rise=std::min(1.f,v.rise+attackStep);
                if(v.ending){
                    v.env*=v.fall;
                    if(--v.remaining==0){v.sample=nullptr;break;}
                }
            }
        }
        for(int j=0;j<count;++j){
            float a=std::abs(left[j]);
            if(a>.86f)left[j]=std::copysign(.86f+.14f*std::tanh((a-.86f)/.14f),left[j]);
            right[j]=left[j];
        }
        clock+=count;
    }
};
