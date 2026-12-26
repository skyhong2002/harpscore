#include "Engine.hpp"
#include "public.sdk/source/main/pluginfactory.h"
#include "public.sdk/source/vst/vstaudioeffect.h"
#include "public.sdk/source/vst/vsteditcontroller.h"
#include "pluginterfaces/vst/ivstevents.h"
#include "pluginterfaces/vst/ivstprocesscontext.h"
#include "pluginterfaces/base/ibstream.h"
#include "Config.hpp"
#include <atomic>
#include <cstdio>
using namespace Steinberg;
using namespace Steinberg::Vst;

namespace {
std::atomic<uint32_t> instanceSequence{0};

class HarpScore final : public AudioEffect {
    Engine engine{instanceSequence.fetch_add(1,std::memory_order_relaxed)};
    bool playing=false;
#ifdef TRACE_HARPSCORE
    uint64_t blocks=0,eventsIn=0,signalBlocks=0,attacks=0;
    void report(const char* status)const{
        std::fprintf(stderr,"[HarpScore] %s %u %s blocks=%llu events=%llu notes=%llu signal=%llu\n",
                     NAME,engine.instance,status,blocks,eventsIn,attacks,signalBlocks);
    }
#endif
    TSamples position=0;
public:
    HarpScore(){
        setControllerClass(FUID(CONTROLLER_UID));
        processContextRequirements.needTransportState();
#ifdef TRACE_HARPSCORE
        report("created");
#endif
    }
    static FUnknown* make(void*){return static_cast<IAudioProcessor*>(new HarpScore);}
    tresult PLUGIN_API initialize(FUnknown* p)override{
        auto rc=AudioEffect::initialize(p);
        if(rc!=kResultOk)return rc;
        addEventInput(STR16("MIDI"),16);
        addAudioOutput(STR16("Stereo"),SpeakerArr::kStereo);
        engine.softGain=SOFT_GAIN;
        engine.legato=LEGATO;
        engine.pulse=PULSE;
        const auto folder=resources();
        if(!engine.load(folder+L"samples.bin",MODE,MEDIUM_VEL,HARD_VEL,LEVEL))return kResultFalse;
        if(!engine.loadPairs(folder+L"paired.bin"))return kResultFalse;
        if(engine.reedMap==nullptr && !engine.loadReedBank(folder+L"closures.rf"))return kResultFalse;
        return kResultOk;
    }
    tresult PLUGIN_API setBusArrangements(SpeakerArrangement*,int32 n,SpeakerArrangement* out,int32 m)override{
        return n==0&&m==1&&out&&out[0]==SpeakerArr::kStereo?kResultTrue:kResultFalse;
    }
    tresult PLUGIN_API setupProcessing(ProcessSetup& p)override{
        if(!(p.sampleRate>=1000 && p.sampleRate<=2000000))return kResultFalse;
        engine.setup(p.sampleRate);
        return AudioEffect::setupProcessing(p);
    }
    void reset(){
        engine.flush();
        playing=false;
    }
    tresult PLUGIN_API setActive(TBool state)override{
        if(!state)reset();
        return AudioEffect::setActive(state);
    }
    tresult PLUGIN_API setProcessing(TBool state)override{
#ifdef TRACE_HARPSCORE
        report(state?"active":"paused");
#endif
        if(!state)reset();
        return kResultOk;
    }
    uint32 PLUGIN_API getTailSamples()override{
        return uint32(std::ceil(engine.tailUs*engine.rate*1.e-6));
    }
    tresult PLUGIN_API getState(IBStream* stream)override{
        int32 tag=MODE;
        return stream?stream->write(&tag,4,nullptr):kInvalidArgument;
    }
    tresult PLUGIN_API setState(IBStream*)override{return kResultOk;}
    tresult PLUGIN_API process(ProcessData& b)override{
        if(b.symbolicSampleSize!=kSample32||b.numSamples<0)return kResultFalse;
        if(b.processContext){
            auto& c=*b.processContext;
            bool running=c.state&ProcessContext::kPlaying;
            if(running&&(!playing||c.projectTimeSamples<position))engine.flush();
            if(!running&&playing)engine.releaseAll();
            position=c.projectTimeSamples;
            playing=running;
        }
        bool output=b.outputs && b.numOutputs>0 && b.outputs[0].numChannels==2 &&
            b.outputs[0].channelBuffers32 && b.outputs[0].channelBuffers32[0] &&
            b.outputs[0].channelBuffers32[1];
        if(output)b.outputs[0].silenceFlags=0;
        int cur=0;
        auto until=[&](int pos){
            if(output&&pos>cur){
                auto channels=b.outputs[0].channelBuffers32;
                engine.render(channels[0]+cur,channels[1]+cur,pos-cur);
            }
            cur=pos;
        };
        auto* events=b.inputEvents;
        const int count=events?events->getEventCount():0;
#ifdef TRACE_HARPSCORE
        ++blocks;
        eventsIn+=count;
#endif
        for(int i=0;i<count;){
            // Find all reeds at this exact sample time, including duplicates.
            Event event{};
            if(events->getEvent(i,event)!=kResultOk){++i;continue;}
            until(std::clamp<int>(event.sampleOffset,cur,b.numSamples));
            unsigned avoid=0;
            int end=i;
            do {
                if(event.busIndex==0&&event.type==Event::kNoteOnEvent&&event.noteOn.velocity>0)
                    avoid|=engine.history(event.noteOn.pitch);
            }while(++end<count && events->getEvent(end,event)==kResultOk && event.sampleOffset<=cur);
            for(;i<end;++i){
                if(events->getEvent(i,event)!=kResultOk||event.busIndex!=0)continue;
                if(event.type==Event::kNoteOnEvent){
                    auto& n=event.noteOn;
#ifdef TRACE_HARPSCORE
                    if(n.velocity>0)++attacks;
#endif
                    if(n.velocity>0)engine.start(n.pitch,n.channel,n.noteId,n.velocity,n.tuning,avoid);
                    else engine.stop(n.pitch,n.channel,n.noteId);
                }else if(event.type==Event::kNoteOffEvent){
                    auto& n=event.noteOff;
                    engine.stop(n.pitch,n.channel,n.noteId);
                }
            }
        }
        until(b.numSamples);
#ifdef TRACE_HARPSCORE
        if(output){
            auto* left=b.outputs[0].channelBuffers32[0];
            if(std::any_of(left,left+b.numSamples,[](float x){return x!=0.f;}))++signalBlocks;
        }
#endif
        return kResultOk;
    }
};
class Control final : public EditController {
public:
    static FUnknown* make(void*){return static_cast<IEditController*>(new Control);}
    tresult PLUGIN_API setComponentState(IBStream*)override{return kResultOk;}
};
}
BEGIN_FACTORY("HarpScore","","",PFactoryInfo::kNoFlags)
DEF_CLASS2(PROCESSOR_ID,PClassInfo::kManyInstances,kVstAudioEffectClass,NAME,0,"Instrument|Sampler",VERSION_STRING,kVstVersionString,HarpScore::make)
DEF_CLASS2(CONTROLLER_ID,PClassInfo::kManyInstances,kVstComponentControllerClass,NAME " Controller",0,"",VERSION_STRING,kVstVersionString,Control::make)
END_FACTORY
