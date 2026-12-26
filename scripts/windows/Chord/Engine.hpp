#pragma once
#include <algorithm>
#include <array>
#include <bitset>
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
// Count distinct sample-accurate attacks, never the number of reeds in a
// chord. A breath contour is frozen at note-on and needs no future events.
struct Breath {
    float begin=0,invSpan=0,drop=0,relaxAt=0,invRecovery=0,push=0;
    static float blend(float t){
        t=std::clamp(t,0.f,1.f);
        return t*t*(3.f-2.f*t);
    }
    float amplitude(uint64_t age)const{
        // If a written note extends past the expected articulation, slowly
        // settle onto a sustained reed. Never retrigger or end a voice here.
        const auto f=float(age);
        // Sustain the reed before a late, short air release. Restore
        // long-note level gradually if the short-note estimate was wrong.
        const float close=blend((f-begin)*invSpan);
        const float relax=blend((f-relaxAt)*invRecovery);
        return 1.f+push*(1.f-close)-drop*close*(1.f-.94f*relax);
    }
};
struct PulseTracker {
    uint64_t last=UINT64_MAX, priorGap=0, gate=0;
    bool established=false;
    int run=0;
    Breath shape;
    void noteOff(uint64_t born,uint64_t at){
        if(last==born && at>born)gate=at-born;
    }
    Breath attack(uint64_t at,double rate,int program,int take,bool sameKeys=true){
        if(at==last)return shape;
        const uint64_t gap=last==UINT64_MAX?0:at-last;
        last=at;
        const bool wind=program==0,bass=program==8;
        const bool quick=1000.*gap>=(wind?103.:135.)*rate && 1000.*gap<=(wind?245.:405.)*rate;
        const float ratio=priorGap ? float(gap)/priorGap : 0.f;
        const bool regular=ratio>.89f && ratio<1.12f;
        const bool subdivided=!wind && ((ratio>.46f && ratio<.54f)||(ratio>1.87f && ratio<2.13f));
        const bool shortGate=gate && 1000.*gate<=405.*rate;
        const bool engage=quick && shortGate && sameKeys && (regular||subdivided);
        shape={};
        if(engage){
            // A breath in chord playing is shared across all sounding reeds.
            // Infer the air speed from previous gates, not the upcoming score.
            constexpr float timing[]={.92f,1.07f,.85f,1.0f};
            constexpr float bassDb[]={4.0f,4.9f,3.5f,4.5f};
            constexpr float chordDb[]={8.4f,9.6f,7.4f,9.1f};
            constexpr float windDb[]={1.45f,2.15f,1.35f,2.4f};
            const float duration=std::clamp(float(gate),float(.105*rate),float(.405*rate));
            const float depth=(wind?windDb:bass?bassDb:chordDb)[take]
                *(established?1.f:.68f)*(subdivided?.70f:1.f);
            // Accents follow the short-note group, separately on each part.
            // Neither the MIDI velocity nor the choice of layer is changed.
            const float ref=wind?.12f:bass?.16f:.56f;
            const float accent=(run%2 ? -.41f : .40f)*(wind?.19f:bass?.32f:.77f);
            const float bias=(take==1?-.26f:take==2?.32f:.02f);
            shape.push=std::pow(10.f,.05f*(ref+accent+bias))-1.f;
            shape.begin=duration*(wind?.72f:bass?.68f:.60f)*timing[take];
            const float end=duration*(wind?.97f:bass?.92f:.88f)*(.69f+.31f*timing[take]);
            shape.invSpan=1.f/(end-shape.begin);
            shape.drop=1.f-std::pow(10.f,-depth*.05f);
            shape.relaxAt=duration*1.04f;
            shape.invRecovery=1.f/float(rate*(wind?.37:bass?.48:.55));
        }
        gate=0;
        priorGap=quick?gap:0;
        established=engage;
        run=engage?(run+1)%8:0;
        return shape;
    }
};

struct Voice {
    int slotTake=0;
    uint64_t cutAt=UINT64_MAX;
    float state700=0.f,state2300=0.f,longMix=0.f,closeMs=1.f,airLevel=0.f;
    bool tailActive=false;
    bool groupMute=false,groupTune=false;float groupVel=0.f;uint64_t restore=UINT64_MAX;
    // Per-voice measurements remain independent. No fixed-cycle modulation.
    float colourState=0.f,colourPole=0.f,colourGain=1.f,pressureScale=0.f;
    float offWeight=0.f,offEdge=0.f,vary=1.f;
    double nextFall=1.,fallRatio=1.;

    const Sample* sample=nullptr;
    double cursor=0,step=1;
    float gain=0,env=1,fall=0,rise=0;
    int key=0,ch=0,id=-1;
    uint32_t remaining=0;
    uint64_t order=0;
    bool ending=false;
    uint64_t born=0,released=0,joined=0;
    float legIn=0,legOut=0,filtered=0,reedTrim=0,lowState=0,quickTongue=0;
    Breath breath;
};

struct Engine {
    std::array<std::array<std::array<Sample,4>,128>,3> sounds{};
    std::array<Voice,128> voices{};
    Rotation rotation;
    uint64_t clock=0,serial=0;
    int program=-1,medium=64,hard=81;
    double rate=44100;
    float bassAlpha=1;
    float gain=1,attackStep=0,softGain=1;
    bool legato=false,pending=false,pulse=false;
    PulseTracker pulses;
    std::bitset<128> chordKeys,previousChord;
    // All note-ons at one sample time form one attack. Wait for the first
    // actual output frame to compare the whole set, including events split
    // across calls. Duplicate reeds keep separate voices and share the curve.
    // Optional immutable whole-instrument recordings.
    // Every ordinary key voice runs throughout the event. The exact set is
    // inspected at the first actual frame, after all zero-length deliveries.
    struct Whole {
        const float* pcm=nullptr;
        const float* ending=nullptr;
        int sr=0,a=0,b=0,m=0;
        float level=1.f;
    };
    struct Set {
        std::bitset<128> keys{};
        std::array<uint8_t,128> multiplicity{};
        std::array<Whole,4> takes{};
    };
    struct Hit {
        const Whole* sample=nullptr;
        uint64_t stamp=0;
        uint64_t off=UINT64_MAX,fade=UINT64_MAX;
        double pos=0.,tail=0.,step=1.;
        float level=1.f,endScale=1.f,corr=0.f;
        std::array<float,36> energy{};
        int bin=0,num=0;
        double sum=0.;
    };
    std::array<Set,12> groups{};
    std::array<Hit,8> hits{};
    int hitsStarted=0,partialStops=0,wholeStops=0;
    void attachEnding(Hit& h){
        const auto& s=*h.sample;
        const int width=std::min(s.m,int(s.sr*.024));
        double ref=0.;
        for(int i=0;i<width;++i)ref+=s.ending[i]*s.ending[i];
        const int frames=std::min(h.num,24)*std::max(1,int(rate*.001));
        double hold=0.;
        for(int i=0;i<24;++i)hold+=h.energy[(h.bin+36-i)%36];
        if(width<2 || frames<4 || !(ref>1.e-13 && hold>1.e-13)){
            h.fade=clock;
            return;
        }
        const double scale=std::sqrt(hold*width/(ref*frames));
        if(scale<.09 || scale>3.){h.fade=clock;return;}
        h.off=clock;
        h.endScale=float(std::min(1.65,scale));
        // Find a same-take continuation near the beginning of the fresh tail.
        // No playback events beyond this frame are inspected.
        const int w=int(.012*s.sr),maxShift=std::min(int(s.sr*.009),s.m-w-2);
        double best=-2.;
        for(int shift=0;shift<=maxShift;shift+=2){
            double xy=0.,xx=0.,yy=0.;
            for(int j=0;j<w;j+=4){
                int at=int(h.pos)+j;
                if(at>=s.b)at=s.a+(at-s.a)%(s.b-s.a);
                const double x=s.pcm[at],y=s.ending[shift+j];
                xy+=x*y;xx+=x*x;yy+=y*y;
            }
            const double fit=xy/std::sqrt(xx*yy+1.e-22);
            if(fit>best){h.tail=shift;best=fit;}
        }
        h.corr=float(std::clamp(best,0.,1.));
    }

    // The original reeds sound continuously, including at attack. Recover
    // the original pressure early. Ease the extra tongue off independently.
    // Freeze both gains at release. No future event or duration is consulted.
    float sharedWeight(bool keys,uint64_t,uint64_t frozen)const{
        const float ms=float(frozen)*msPerFrame;
        if(keys)return .93f+.07f*ease((ms-16.f)/92.f);
        return .37f*(1.f-ease((ms-32.f)/134.f));
    }
    float keySupport(const Voice& v,uint64_t now)const{
        const uint64_t released=v.ending?v.released:UINT64_MAX;
        const auto since=std::min({now,released,v.restore})-v.born;
        const float part=sharedWeight(true,now-v.born,since);
        if(v.restore==UINT64_MAX)return part;
        const float amount=ease(float(now-v.restore)*msPerFrame/12.f);
        return part+(1.f-part)*amount;
    }
    void resolveWhole(){
        if(program!=21)return;
        const bool incoming=chordKeys.any();
        for(auto& h:hits)if(h.sample && h.fade==UINT64_MAX){
            if(h.off!=UINT64_MAX){
                if(incoming)h.fade=clock;
                continue;
            }
            bool any=false,part=false;
            for(const auto& v:voices)if(v.sample && v.born==h.stamp && v.groupMute){
                if(v.ending)part=true;else any=true;
            }
            if(!any){
                ++wholeStops;
                if(incoming)h.fade=clock;else attachEnding(h);
            }else if(part || incoming){
                ++partialStops;
                h.fade=clock;
                for(auto& v:voices)if(v.sample && v.born==h.stamp && !v.ending && v.groupMute)v.restore=clock;
            }
        }
        if(!incoming)return;
        float dynamic=-1.f;
        std::bitset<128> keys;
        std::array<uint8_t,128> multiplicity{};
        for(const auto& v:voices)if(v.sample){
            if(v.born!=clock){if(!v.ending)return;continue;}
            if(v.ending || !v.groupTune)return;
            ++multiplicity[v.key];
            if(dynamic<0.f)dynamic=v.groupVel;
            if(dynamic!=v.groupVel)return;
            keys.set(v.key);
        }
        if(keys.none() || keys!=chordKeys || rotation.previous<0)return;
        const Whole* sample=nullptr;
        for(const auto& g:groups)if(g.keys==keys && g.multiplicity==multiplicity){
            for(const auto& t:g.takes)if(!t.pcm)return;
            sample=&g.takes[rotation.previous];break;
        }
        if(!sample)return;
        for(auto& h:hits)if(!h.sample){
            h=Hit{};
            h.sample=sample;h.step=sample->sr/rate;
            h.level=sample->level*amplitude(dynamic)/amplitude(72.f/127.f);
            h.stamp=clock;
            for(auto& v:voices)if(v.sample && v.born==clock)v.groupMute=true;
            ++hitsStarted;break;
        }
    }
    void renderWhole(float* left,int frames){
        if(program!=21)return;
        const int period=std::max(1,int(rate*.001));
        for(auto& h:hits)if(h.sample){
            const auto& s=*h.sample;
            for(int j=0;j<frames;++j){
                const auto frame=clock+j;
                if(h.pos>=s.b)h.pos=s.a+std::fmod(h.pos-s.a,double(s.b-s.a));
                const int i=int(h.pos),next=(i+1==s.b?s.a:i+1);
                const float x=s.pcm[i]+float(h.pos-i)*(s.pcm[next]-s.pcm[i]);
                h.pos+=h.step;
                float y=x;
                if(h.off==UINT64_MAX){
                    if((frame-h.stamp)%period==0){
                        h.bin=(h.bin+1)%36;h.energy[h.bin]=0.f;
                        if(h.num<36)++h.num;
                    }
                    h.energy[h.bin]+=x*x;
                }else{
                    const int at=int(h.tail);
                    if(at+1>=s.m){h.sample=nullptr;break;}
                    const float r=s.ending[at]+float(h.tail-at)*(s.ending[at+1]-s.ending[at]);
                    const float u=ease(float(frame-h.off)*msPerFrame/15.f);
                    const float end=ease(float((s.m-1-h.tail)/h.step)*msPerFrame/9.f);
                    y=((1.f-u)*x+u*r*h.endScale)*end/std::sqrt(1.f-2.f*u*(1.f-u)*(1.f-h.corr));
                    h.tail+=h.step;
                }
                if(h.fade!=UINT64_MAX){
                    const float down=1.f-ease(float(frame-h.fade)*msPerFrame/12.f);
                    if(down<=0.f){h.sample=nullptr;break;}
                    y*=down;
                }
                const auto frozen=std::min({frame,h.off,h.fade})-h.stamp;
                if(float(frozen)*msPerFrame<166.f)
                    left[j]+=y*h.level*sharedWeight(false,frame-h.stamp,frozen);
            }
        }
    }

#include "pair.inc"
    void resolveChord(){
        resolvePair();
        const Breath shape{}; // Keep real group attacks, never predict an early closure.
        for(auto& v:voices)if(v.sample && v.born==clock)v.breath=shape;
        previousChord=chordKeys;
        chordKeys.reset();
    }
    // Example CC curve supplied explicitly to the test host only. MuseScore
    // normally applies its own dynamic gain AFTER VST instrument processing.
    struct Expression {
        std::array<int32_t,1024> at{};
        std::array<float,1024> value{};
        int count=0;
        int assign(const int32_t* a,const float* v,int n) {
            if(n<0||n>1024||(n&&(!a||!v)))return -1;
            for(int i=0;i<n;++i){
                if(a[i]<0||(i&&a[i]<=a[i-1])||!std::isfinite(v[i])||v[i]<0.f||v[i]>1.f)return -1;
            }
            count=n;
            for(int i=0;i<n;++i){at[i]=a[i];value[i]=v[i];}
            return 0;
        }
        float get(uint64_t frame)const{
            if(!count)return .61f;
            if(frame<=uint64_t(at[0]))return value[0];
            if(frame>=uint64_t(at[count-1]))return value[count-1];
            const auto ix=std::upper_bound(at.begin(),at.begin()+count,int32_t(frame))-at.begin();
            float w=float(frame-at[ix-1])/float(at[ix]-at[ix-1]);
            return value[ix-1]+w*(value[ix]-value[ix-1]);
        }
    } expression;
    void configureAir(Voice& v,float velocity,int take){
        const float fundamental=440.f*std::exp2((v.key-69)/12.f);
        const float pivot=program==0?std::clamp(1.65f*fundamental,1000.f,3200.f):
                          program==8?std::clamp(2.6f*fundamental,510.f,1150.f):1390.f;
        const float a=std::tan(3.14159265f*std::min(pivot/float(rate),.405f));
        v.colourPole=a/(1.f+a);
        v.pressureScale=program==0?1.f-.63f*ease((v.key-83.f)/13.f):
                        program==8?.68f:.51f;
        const float bias=std::clamp(5.2f*(velocity-72.f/127.f),-1.60f,1.42f);
        v.colourGain=std::pow(10.f,.05f*bias*v.pressureScale);
        constexpr float session[4]={1.015f,.946f,1.054f,.983f};
        v.vary=session[take]*(.966f+.059f*velocity);
        v.offEdge=(program==0?-.37f:program==8?-.12f:.039f);
    }
    // Independently sampled three-band pressure trajectories. Caller supplies
    // immutable curves in amplitude units on a 1 ms grid. No note-on lookahead.
    struct EndSample {
        const float* gains=nullptr;
        int n=0;
        const float* noise=nullptr;
        int m=0;
        float pressure(int band,float t)const{
            if(t>=n-1)return 0.f;
            const auto* p=gains+band*n;
            const int i=int(t);
            return p[i]+(p[i+1]-p[i])*(t-i);
        }
        float air(float t)const{
            const float u=t*32.f;
            if(u>=m-1)return 0.f;
            const int i=int(u);
            return noise[i]+(noise[i+1]-noise[i])*(u-i);
        }
    };
    EndSample closures[4][2]{};
    int tailFlags=0,tailsStarted=0,airIssued=0,interrupted=0;
    float alpha700=0.f,alpha2300=0.f;
    bool checkAir=false;
    static float pole(float f,float sr){
        const float a=std::tan(3.141592654f*f/sr);
        return a/(1.f+a);
    }
    void interruptTail(Voice& v){
        if(v.cutAt!=UINT64_MAX)return;
        v.cutAt=clock;
        ++interrupted;
        const float half=std::min(1.f,float(clock-v.born)*msPerFrame/145.f);
        v.closeMs=25.f+half*21.f;
        v.remaining=std::min(v.remaining,uint32_t(std::ceil(v.closeMs/msPerFrame))+1);
    }
    void beginTail(Voice& v){
        ++tailsStarted;
        checkAir=true;
        v.tailActive=true;
        const float held=float(clock-v.born)*msPerFrame;
        v.longMix=ease((held-150.f)/330.f);
        const auto& p=closures[v.slotTake];
        auto span=[](const EndSample& q){return std::max(float(q.n-1),float(q.m-1)/32.f);};
        const float a=v.longMix<1.f?span(p[0]):0.f;
        const float b=v.longMix>0.f?span(p[1]):0.f;
        v.remaining=uint32_t(std::ceil(std::max(a,b)/msPerFrame))+1;
        v.nextFall=1.;v.fallRatio=1.;
        if(held<30.f)interruptTail(v);
        for(const auto& other:voices)if(other.sample&&!other.ending&&other.ch==v.ch&&other.born==clock){
            interruptTail(v);break;
        }
    }
    void finishGesture(){
        if(!checkAir)return;
        checkAir=false;
        Voice* owner=nullptr;
        float peak=0.f;
        int count=0;
        for(auto& v:voices)if(v.sample){
            if(!v.ending)return;
            if(v.tailActive&&v.released==clock&&v.cutAt==UINT64_MAX){
                ++count;
                if(!owner||v.key<owner->key)owner=&v;
                peak=std::max(peak,amplitude(v.groupVel));
            }
        }
        if(!owner)return;
        ++airIssued;
        owner->airLevel=peak/amplitude(72.f/127.f)*std::sqrt(std::min(8,count)*.125f);
    }
    float closeReed(Voice& v,float x,uint64_t frame)const{
        // Complementary first-order low/mid/high split. Filter states track
        // the sounding reed from the first frame. No reset at key-up.
        float a=(x-v.state700)*alpha700;
        const float low=v.state700+a;
        v.state700+=2.f*a;
        a=(x-v.state2300)*alpha2300;
        const float midLow=v.state2300+a;
        v.state2300+=2.f*a;
        if(!v.tailActive||frame==v.released)return x;
        const auto& p=closures[v.slotTake];
        const float t=float(frame-v.released)*msPerFrame;
        const float weight=v.longMix;
        auto shape=[&](int b){
            const float u=p[0].pressure(b,t),w=p[1].pressure(b,t);
            return u+(w-u)*weight;
        };
        const float h=shape(2),m=shape(1),l=shape(0);
        return x*h+midLow*(m-h)+low*(l-m);
    }
    float breathEnd(const Voice& v,uint64_t frame)const{
        if(!v.airLevel||frame==v.released)return 0.f;
        const auto& p=closures[v.slotTake];
        const float t=float(frame-v.released)*msPerFrame;
        const float a=p[0].air(t),b=p[1].air(t);
        return v.airLevel*(a+(b-a)*v.longMix);
    }
    void nextAttack(Voice& v){
        if(v.tailActive){interruptTail(v);return;}
        // A fresh tongue supersedes the previous breath. Preserve the existing
        // pressure exactly at this frame, then fade without a step.
        const double limit=(program==8?.063:.050)*rate;
        v.nextFall=std::min(v.nextFall,std::exp(-9.226/limit));
        v.remaining=std::min(v.remaining,uint32_t(std::ceil(limit)));
    }
    void releaseAir(Voice& v){
        if(tailFlags==255){beginTail(v);return;}
        const float held=float(clock-v.born)/float(rate);
        const float longRatio=ease((held-.115f)/.36f);
        const float shot=program==0?.029f:program==8?.039f:.035f;
        const float longNote=program==0?.092f-.021f*ease((v.key-66.f)/24.f):
                             program==8?.116f-.022f*ease((v.key-36.f)/28.f):.111f;
        const double t18=std::clamp((shot+longRatio*(longNote-shot))*v.vary,.024f,.119f)*rate;
        // -12u - 6u^2 dB gives a smooth pressure fall. u=1 crosses -18 dB.
        const double step=-std::log(10.)/(20.*t18);
        v.nextFall=std::exp(step*(12.+6./t18));
        v.fallRatio=std::exp(step*12./t18);
        v.remaining=uint32_t(std::ceil(2.79*t18));
        v.offWeight=float(1.62/t18);
        for(const auto& other:voices)
            if(other.sample&&!other.ending&&other.ch==v.ch&&other.born==clock){nextAttack(v);break;}
    }
    float pressureColour(Voice& v,float x,uint64_t frame)const{
        const float diff=(x-v.colourState)*v.colourPole;
        const float low=v.colourState+diff;
        v.colourState+=2.f*diff;
        float g=v.colourGain;
        if(expression.count){
            const float command=std::clamp(1.18f*(expression.get(frame)-.61f),-.43f,.40f);
            g*=1.f+v.pressureScale*command;
        }
        if(v.ending&&v.offWeight>0.f)g*=1.f+v.offEdge*ease(float(frame-v.released)*v.offWeight);
        return x+(g-1.f)*(x-low);
    }
    uint64_t soloOrder=0;
    float pressureAlpha=1,msPerFrame=0;
    static bool protectedKey(int key){return key==59||key==60||key==62;}
    static float ease(float x){
        x=std::clamp(x,0.f,1.f);
        return x*x*(3.f-2.f*x);
    }
    // Resolve only when time advances. This includes all voices on a sample
    // boundary even if a host sends on-before-off or splits an event group.
    void resolveTransition(){
        pending=false;
        Voice* next=nullptr;
        Voice* prior=nullptr;
        int started=0,held=0;
        for(auto& v:voices)if(v.sample){
            if(v.born==clock){next=&v;++started;}
            if(!v.ending)++held;
            if(v.order==soloOrder)prior=&v;
        }
        soloOrder=0;
        if(started!=1 || held!=1 || !next || next->ending)return;
        soloOrder=next->order;
        if(!prior || !prior->ending || prior->ch!=next->ch || prior->key==next->key ||
           protectedKey(prior->key) || protectedKey(next->key))return;
        const auto gap=clock-prior->released;
        const auto duration=prior->released-prior->born;
        // A detached grace note may have a small gap in absolute time.
        if(gap*1000.>=15.*rate || duration<=2*gap)return;
        const float strength=1.f-ease((gap*msPerFrame-4.f)/11.f);
        // Fast runs need a clear tongue. Blend gently for close, sustained notes.
        if(std::abs(next->key-prior->key)>5)return;
        if(duration*msPerFrame<232.f){
            // Soften only the tongue at the inside of quick solo runs.
            // No overlap or new note is added; leave the first reed intact.
            if(duration*msPerFrame>=92.f){
                next->quickTongue=(next->breath.drop>0.f?.69f:.44f)*strength;
                // Retain a little of the previous reed through the change
                // without extending its programmed release.
                prior->joined=clock;
                prior->legOut=.039f*strength;
            }
            return;
        }
        const float join=.56f*strength*ease((duration*msPerFrame-232.f)/92.f);
        next->legIn=join;
        prior->joined=clock;
        prior->legOut=join*std::min(.067f,float(6900./prior->sample->releaseUs));
    }
    // MuseScore 4.7.7 applies expression again after each VST instrument
    // with single-note dynamics. Compensate only at note-on, without
    // changing sample choice, upcoming expression or the reed envelope.
    float amplitude(float v)const{
        constexpr float velocity[]={0.f,.14f,.29f,.43f,.57f,.71f,.86f,1.f};
        constexpr float level[]={0.f,.925f,1.025f,.990f,.952f,.855f,.765f,.725f};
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
    // Optional read-only pressure and attack data. Load once, off the audio
    // thread, after the base bank and before its first event. A failed load
    // leaves the original reed engine and all sample tables untouched.
    void* reedMap=nullptr;
    size_t reedLength=0;
    using CurveSet=std::array<std::array<EndSample,2>,4>;
    bool readReedTable(const void* base,size_t size){
        if(program!=21||clock||serial||tailFlags||size<24||size>64*1024*1024||size%4)return false;
        const auto* p=static_cast<const uint8_t*>(base);
        const auto* end=p+size;
        uint32_t hdr[6];
        std::memcpy(hdr,p,24);p+=24;
        if(hdr[0]!=0x31324652u||hdr[1]!=1||hdr[2]!=size||hdr[3]!=8||hdr[4]>12)return false;
        uint32_t check=2166136261u;
        for(auto q=p;q!=end;++q)check=(check^*q)*16777619u;
        if(hdr[5]!=check)return false;
        auto number=[&](){
            uint32_t n=UINT32_MAX;
            if(end-p>=4){std::memcpy(&n,p,4);p+=4;}
            return n;
        };
        auto samples=[&](uint32_t n,float min,float max)->const float*{
            if(n>size_t(end-p)/4)return nullptr;
            const auto* arr=reinterpret_cast<const float*>(p);
            for(size_t i=0;i<n;++i)if(!std::isfinite(arr[i])||arr[i]<min||arr[i]>max)return nullptr;
            p+=n*4;
            return arr;
        };
        CurveSet proposed{};
        uint32_t us=tailUs;
        for(auto& rr:proposed)for(auto& m:rr){
            const auto n=number(),k=number();
            if(n<4||n>501||k<1||k>16000)return false;
            const auto* g=samples(3*n,0.f,1.5f);
            const auto* y=samples(k,-.2f,.2f);
            if(!g||!y||y[0]!=0.f||y[k-1]!=0.f)return false;
            for(int j=0;j<3;++j)if(g[j*n]!=1.f||g[(j+1)*n-1]!=0.f)return false;
            m={g,int(n),y,int(k)};
            us=std::max(us,std::max((n-1)*1000,(k*1000+31)/32));
        }
        std::array<Set,12> mapped{};
        for(unsigned i=0;i<hdr[4];++i){
            auto& group=mapped[i];
            const auto count=number();
            if(count<2||count>32)return false;
            for(unsigned j=0;j<count;++j){
                const auto key=number();
                if(key>=128||!sounds[0][key][0].wave)return false;
                group.keys.set(key);++group.multiplicity[key];
            }
            for(unsigned j=0;j<i;++j)if(group.multiplicity==mapped[j].multiplicity)return false;
            for(auto& t:group.takes){
                const auto sr=number(),n=number(),a=number(),b=number(),k=number();
                if(sr<8000||sr>96000||n>sr*12||a>=b||b>n||b-a<16||k<sr/32||k>sr)return false;
                const auto* level=samples(1,1.e-7f,100.f);
                const auto* x=samples(n,-8.f,8.f);
                const auto* tail=samples(k,-8.f,8.f);
                if(!level||!x||!tail)return false;
                t={x,tail,int(sr),int(a),int(b),int(k),*level};
                us=std::max(us,uint32_t(std::ceil(k*1.e6/sr)));
            }
        }
        if(p!=end)return false;
        for(int i=0;i<4;++i)for(int j=0;j<2;++j)closures[i][j]=proposed[i][j];
        groups=mapped;tailFlags=255;tailUs=us;
        return true;
    }
    bool loadReedBank(const std::wstring& file){
        if(reedMap!=nullptr||program!=21||clock||serial||tailFlags)return false;
        size_t n=0;
        void* data=mapBank(file,n,24,64*1024*1024);
        if(data==nullptr)return false;
        if(!readReedTable(data,n)){UnmapViewOfFile(data);return false;}
        reedMap=data;reedLength=n;
        return true;
    }
    ~Engine(){
        if(pairMap!=nullptr)UnmapViewOfFile(pairMap);
        if(reedMap!=nullptr)UnmapViewOfFile(reedMap);
        if(mapping!=nullptr)UnmapViewOfFile(mapping);
    }

    bool load(const std::wstring& file,int mode,int low=64,int high=81,float level=.76f,
              const uint32_t (*index)[9]=nullptr,size_t indexed=0) {
        if(mapping!=nullptr){flush();return program==mode && program>=0;}
        if(mode!=0 && mode!=8 && mode!=21)return false;
        mapping=mapBank(file,length,12,512*1024*1024);
        if(mapping==nullptr)return false;
        auto data=static_cast<const uint8_t*>(mapping);
        uint32_t head[3];
        std::memcpy(head,data,sizeof head);
        const unsigned layers=mode==0?2:3;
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
            if(layer>=layers||key>127||take>3||sr<400||sr>384000||root>127||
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
        hard=mode==0?128:high;
        gain=level;
        setup(rate);
        return true;
    }
    void setup(double sampleRate){
        rate=sampleRate;
        alpha700=pole(700.f,float(rate));alpha2300=pole(2300.f,float(rate));
        attackStep=float(1./(.001*rate));
        msPerFrame=float(1000./rate);
        bassAlpha=float(1.-std::exp(-2.*3.141592653589793*530./rate));
        pressureAlpha=float(1.-std::exp(-2.*3.141592653589793*2600./rate));
        flush();
    }
    void flush(){
        for(auto& v:voices)v=Voice{};
        tailsStarted=airIssued=interrupted=0;checkAir=false;
        serial=clock=soloOrder=0;
        hits={};hitsStarted=partialStops=wholeStops=0;
        pulses={};
        chordKeys.reset();
        previousChord.reset();
        pending=false;
        rotation.reset(program,instance);
    }
    int layer(int velocity)const{return int(velocity>=medium)+int(velocity>=hard);}
    unsigned history(int key)const{
        return key>=0 && key<128 ? rotation.previousByKey[key] : 0;
    }
    int start(int key,int channel,int id,float velocity,float tuning,unsigned avoid=0){
        if(key<0||key>=128||!std::isfinite(velocity)||velocity<=0||program<0)return -1;
        velocity=std::min(velocity,1.f);
        auto& takes=sounds[layer(std::max(1,int(std::round(velocity*127.f))))][key];
        if(!takes[0].wave)return -1;
        Voice* slot=nullptr;
        for(auto& v:voices){
            if(!v.sample){slot=&v;break;}
            if(v.ending && (!slot||v.env<slot->env))slot=&v;
        }
        // Avoid hard cuts of active voices under pathological event loads.
        if(!slot || (slot->sample && slot->env>.001f))return -1;
        // One group draw per onset, independent unison slots on that frame.
        // Keep note ID, key, layer, sample clock and channel intact.
        unsigned same=0;
        if(program==21)for(const auto& old:voices)
            if(old.sample && old.born==clock && !old.ending && old.key==key)++same;
        const int pick=rotation.pick(clock,key,avoid)^int(same&3u);
        const auto& sample=takes[pick];
        auto& v=*slot;
        v=Voice{};
        v.born=clock;v.slotTake=pick;
        v.groupVel=velocity;v.groupTune=std::isfinite(tuning)&&std::abs(tuning)<.001f;
        if(legato && program==0){
            pending=true;
            const auto contour=pulses.attack(clock,rate,0,pick);
            if(!protectedKey(key))v.breath=contour;
        }
        if(pulse && program==8)v.breath=pulses.attack(clock,rate,program,pick);
        if(pulse && program==21)chordKeys[key]=true;
        v.sample=&sample;v.key=key;v.ch=channel;v.id=id;v.order=++serial;
        const double cents=std::isfinite(tuning)?std::clamp(tuning,-1200.f,1200.f):0.f;
        v.step=sample.rate/rate*std::exp2((key-int(sample.root)+cents/100.)/12.);
        v.gain=amplitude(velocity)*gain/32768.f;
        // The upper edge of the bass attack needs less pressure on
        // rearticulation. Never damp the first low note after a rest.
        if(program==8 && pulse && v.breath.drop>0.f){
            v.reedTrim=.19f;
        }
        v.remaining=uint32_t(std::ceil(sample.releaseUs*rate*1.e-6));
        // Vary the pressure fall within the original release budget.
        constexpr float bassRelease[]={1.21f,1.04f,1.38f,1.12f};
        constexpr float chordRelease[]={1.12f,1.35f,1.03f,1.42f};
        const float decay=!pulse?1.f:program==8?bassRelease[pick]:program==21?chordRelease[pick]:1.f;
        v.fall=float(std::exp(-9.226*decay/v.remaining));
        v.nextFall=v.fall;
        configureAir(v,velocity,pick);
        for(auto& old:voices)if(old.sample&&old.ending&&old.ch==channel)nextAttack(old);
        return pick;
    }
    void stop(int key,int channel,int id){
        Voice* slot=nullptr;
        for(auto& v:voices)
            if(v.sample&&!v.ending&&v.ch==channel&&(id>=0?v.id==id:key==v.key)&&
               (!slot||v.order<slot->order))slot=&v;
        if(slot){
            if(slot->born==clock){*slot=Voice{};return;}
            slot->ending=true;
            slot->released=clock;
            releaseAir(*slot);
            // No short-note predictor. Natural note-off processing remains above.
        }
    }
    void releaseAll(){
        for(auto& h:hits)if(h.sample && h.fade==UINT64_MAX)h.fade=clock;
        pulses={};
        chordKeys.reset();
        previousChord.reset();
        pending=false;
        soloOrder=0;
        checkAir=false;
        for(auto& v:voices)if(v.sample){
            if(v.groupMute && !v.ending)v.released=clock;
            if(v.tailActive)interruptTail(v);
            v.ending=true;
        }
    }
    void render(float* left,float* right,int count){
        if(count<=0)return;
        if(pending)resolveTransition();
        resolveWhole();
        if(chordKeys.any())resolveChord();
        finishGesture();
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
                if(v.reedTrim>0.f){
                    float ms=(clock+j-v.born)*msPerFrame;
                    if(ms>124.f)v.reedTrim=0;
                    else {
                        v.lowState+=bassAlpha*(x-v.lowState);
                        x+=v.reedTrim*(1.f-ease((ms-36.f)/88.f))*(v.lowState-x);
                    }
                }
                if(v.quickTongue>0.f){
                    const float ms=(clock+j-v.born)*msPerFrame;
                    if(ms>=58.f)v.quickTongue=0.f;
                    else{
                        v.filtered+=pressureAlpha*(x-v.filtered);
                        x+=v.quickTongue*(1.f-ease((ms-13.f)/45.f))*(.98f*v.filtered-x);
                    }
                }
                if(v.legIn>0.f){
                    const float ms=(clock+j-v.born)*msPerFrame;
                    if(ms>=62.f)v.legIn=0.f;
                    else{
                        // Let the low reed pressure establish earlier and
                        // soften only the tongue edge. No shift of the PCM.
                        v.filtered+=pressureAlpha*(x-v.filtered);
                        const float body=.47f*(1.f-ease((ms-12.f)/19.f));
                        const float edge=.31f*(1.f-ease((ms-24.f)/38.f));
                        x+=v.legIn*(body*v.filtered+edge*(v.filtered-x));
                    }
                }
                x=pressureColour(v,x,clock+j);
                if(tailFlags==255)x=closeReed(v,x,clock+j);
                float amp=v.gain*v.env*v.rise;
                if(v.breath.drop>0.f)amp*=v.breath.amplitude(clock+j-v.born);
                if(v.legOut>0.f){
                    const float ms=(clock+j-v.joined)*msPerFrame;
                    // Ease only the first part of the existing exponential
                    // release. The release still ends on its original frame.
                    if(ms>=37.f)v.legOut=0.f;
                    else{
                        const float weight=1.f-ease((ms-12.f)/25.f);
                        amp*=std::exp(v.legOut*ms*weight);
                    }
                }
                if(!z.end)amp*=float(std::min(1.,(z.size-v.cursor)/v.step*attackStep));
                if(v.groupMute)amp*=keySupport(v,clock+j);
                if(v.tailActive){
                    const float brake=v.cutAt==UINT64_MAX?1.f:1.f-ease(float(clock+j-v.cutAt)*msPerFrame/v.closeMs);
                    amp*=brake;
                    if(v.airLevel)left[j]+=brake*breathEnd(v,clock+j);
                }
                left[j]+=x*amp;
                v.cursor+=v.step;
                v.rise=std::min(1.f,v.rise+attackStep);
                if(v.ending){
                    v.env*=float(v.nextFall);
                    v.nextFall*=v.fallRatio;
                    if(--v.remaining==0){v.sample=nullptr;break;}
                }
            }
        }
        renderWhole(left,count);
        for(int j=0;j<count;++j){
            float a=std::abs(left[j]);
            if(a>.86f)left[j]=std::copysign(.86f+.14f*std::tanh((a-.86f)/.14f),left[j]);
            right[j]=left[j];
        }
        clock+=count;
    }
};
