// SPDX-License-Identifier: GPL-3.0-or-later
// Exercise the pinned OpenAGC command processor. Its generic backend validates
// commands but does not run shaders, so no pixel or speed claim is made here.
#include "../native/anvil_agc.hpp"
#include "anvil_graph.hpp"
#include "anvil_reflection.h"
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <future>
#include <chrono>
#include <vector>

#define CHECK(call) do { int result=(call); if(result!=AGC_OK){ \
    std::fprintf(stderr,"%s failed at line %d (%d)\n",#call,__LINE__,result);std::exit(1); } } while(0)

static std::vector<char> load(const char *path){
    std::ifstream file(path,std::ios::binary|std::ios::ate);
    if(!file || file.tellg()<=0 || file.tellg()>64*1024*1024)std::exit(1);
    std::vector<char> data(size_t(file.tellg()));
    if(!file.seekg(0).read(data.data(),data.size()))std::exit(1);
    return data;
}

static void run(AgcDevice device,AgcQueue queue,AgcComputePipeline pipeline,
                const plz_spec& spec,int quality,const char *path,int w,int h){
    auto fail=[&](const char *where){
        std::fprintf(stderr,"ANVIL quality %d at %dx%d: %s\n",quality,w,h,where);
        std::exit(1);
    };
    const auto layout=plzanvil::Layout::plan(spec,w,h,256);
    auto weights=load(path);
    if(!layout.bytes || weights.size()!=size_t(spec.floats)*4)fail("invalid graph or weights");
    AgcBufferDesc desc=AGC_BUFFER_DESC_INIT;
    desc.usage=AGC_BUFFER_USAGE_STORAGE_BIT;
    desc.flags=AGC_BUFFER_CREATE_UPLOAD_BIT;
    std::vector<float> src(spec.floats),packed(layout.modelBytes/sizeof(float));
    std::memcpy(src.data(),weights.data(),weights.size());
    layout.packWeights(spec,src.data(),packed.data());
    desc.size=layout.modelBytes;
    AgcBuffer model=nullptr,arena=nullptr;
    CHECK(agcCreateBuffer(device,&desc,&model));
    CHECK(agcWriteBuffer(model,0,packed.data(),layout.modelBytes));
    desc.flags|=AGC_BUFFER_CREATE_READBACK_BIT;
    desc.size=layout.bytes;
    CHECK(agcCreateBuffer(device,&desc,&arena));
    AgcCommandBufferDesc commands=AGC_COMMAND_BUFFER_DESC_INIT;
    commands.queue_type=kAgcQueueCompute;
    commands.capacity_dwords=65536;
    AgcCommandBuffer cmd=nullptr;
    CHECK(agcCreateCommandBuffer(device,&commands,&cmd));
    const auto& input=layout.tensors[0];
    std::vector<float> source(input.bytes()/sizeof(float),.25f);
    AgcFenceDesc fenceDesc=AGC_FENCE_DESC_INIT;
    AgcFence fence=nullptr;
    CHECK(agcCreateFence(device,&fenceDesc,&fence));
    const auto& output=layout.tensors[spec.count];
    std::vector<float> pixels(output.bytes()/sizeof(float),-5.f);
    plzanvil::GraphQueue graph(queue,cmd,pipeline,model,arena,fence,spec,quality,w,h);
    if(plzanvil::recordGraph(cmd,pipeline,model,arena,spec,w-1,h,false)!=AGC_ERROR_INVALID_ARGUMENT ||
       graph.submit(source.data(),input.bytes()-1)!=AGC_ERROR_INVALID_ARGUMENT)fail("invalid-input rejection");
    // The first upload can expire before the initial arena acquisition.
    // Its recording must remain valid for the next pair, without a fence.
    const int32_t expired=graph.submit(source.data(),input.bytes(),1,[]()->int64_t{return 1;});
    if(expired!=AGC_ERROR_TIMEOUT || graph.inFlight()){
        std::fprintf(stderr,"pre-submit result=%d inFlight=%d\n",expired,int(graph.inFlight()));
        fail("pre-submit timeout");
    }
    AgcCommandBufferState initial{};
    CHECK(agcGetCommandBufferState(cmd,&initial));
    if(initial!=AGC_COMMAND_BUFFER_STATE_EXECUTABLE)fail("initial command state");
    for(int frame=0;frame<3;frame++){
        source[0]=float(frame);
        CHECK(graph.submit(source.data(),input.bytes()));
        if(!graph.inFlight() || graph.submit(source.data(),input.bytes())!=AGC_ERROR_BUSY ||
           graph.finish(pixels.data(),output.bytes()-1,1000000)!=AGC_ERROR_INVALID_ARGUMENT)fail("in-flight exclusion");
        if(frame==1){
            pixels[0]=-5.f;
            if(graph.finish(pixels.data(),output.bytes(),0)!=AGC_ERROR_TIMEOUT ||
               graph.finish(pixels.data(),output.bytes(),1000000)!=AGC_ERROR_INVALID_STATE ||
               graph.submit(source.data(),input.bytes())!=AGC_ERROR_BUSY)fail("timed-out fence exclusion");
            CHECK(graph.drain(1000000));
            if(pixels[0]!=-5.f)fail("timeout changed output");
        }else CHECK(graph.finish(pixels.data(),output.bytes(),1000000));
        if(graph.inFlight())fail("fence not retired");
        AgcCommandBufferState state{};
        CHECK(agcGetCommandBufferState(cmd,&state));
        if(state!=(frame?AGC_COMMAND_BUFFER_STATE_EXECUTABLE:AGC_COMMAND_BUFFER_STATE_INITIAL))fail("command reset state");
    }
    plz_compute frame{quality,w,h,source.data(),pixels.data(),
                      input.bytes(),output.bytes(),&graph,plzanvil::GraphQueue::execute};
    if(quality==PLZ_ANVIL_COMPACT_QUALITY){
        // A compact graph must be checked against the compact runtime key,
        // not inferred from an older S/M layer-count convention.
        frame.quality=2;
        if(frame.run(&frame,0,[]()->int64_t{return 0;})!=PLZ_REFINE_UNAVAILABLE || graph.inFlight())
            fail("compact rejected the wrong model key");
        frame.quality=quality;
    }
    // Each model and resolution starts its own submission window.
    static thread_local int64_t elapsed;
    elapsed=0;
    auto tick=[]()->int64_t{return ++elapsed;};
    pixels[0]=-8.f;
    if(frame.run(&frame,1,tick)!=PLZ_REFINE_DEADLINE || graph.inFlight()){
        std::fprintf(stderr,"%dx%d: expired frame reached submission\n",w,h);
        fail("expired frame reached submission");
    }
    elapsed=0;
    if(frame.run(&frame,2,tick)!=PLZ_REFINE_DEADLINE || graph.inFlight() || pixels[0]!=-8.f){
        std::fprintf(stderr,"%dx%d: expired upload reached submission\n",w,h);
        fail("expired upload reached submission");
    }
    elapsed=0;
    if(frame.run(&frame,3,tick)!=PLZ_REFINE_DEADLINE || !graph.inFlight() || pixels[0]!=-8.f){
        std::fprintf(stderr,"%dx%d: post-submit timeout failed (tick=%lld, pending=%d)\n",
                     w,h,static_cast<long long>(elapsed),int(graph.inFlight()));
        fail("post-submit timeout failed");
    }
    CHECK(graph.drain(1000000));
    // The fence signaled, but the remaining budget elapsed before the
    // output copy. No stale pixels and no further drain should be needed.
    elapsed=0;
    if(frame.run(&frame,4,tick)!=PLZ_REFINE_DEADLINE || graph.inFlight() || pixels[0]!=-8.f){
        std::fprintf(stderr,"%dx%d: expired fence copied stale output or retained ownership\n",w,h);
        fail("expired fence copied stale output or retained ownership");
    }
    elapsed=0;
    if(frame.run(&frame,5,tick)!=PLZ_REFINE_DEADLINE || graph.inFlight())fail("fence retirement timeout");
    if(frame.run(&frame,0,tick)!=PLZ_REFINE_APPLIED || graph.inFlight()){
        std::fprintf(stderr,"%dx%d: graph did not recover after drain\n",w,h);
        fail("graph did not recover after drain");
    }
    // Reuse the same queue across matrix changes, then return to RGB.
    frame.pair_format=48;
    if(frame.run(&frame,0,tick)!=PLZ_REFINE_UNAVAILABLE || graph.inFlight())fail("invalid matrix accepted");
    for(int format:{PLZ_PAIR_709,PLZ_PAIR_709,PLZ_PAIR_601,PLZ_PAIR_RGB}){
        frame.pair_format=format;
        if(frame.run(&frame,0,tick)!=PLZ_REFINE_APPLIED || graph.inFlight())fail("matrix switch dispatch");
    }
    frame.delta_flags=PLZ_DELTA;
    if(frame.run(&frame,0,tick)!=PLZ_REFINE_UNAVAILABLE || graph.inFlight())fail("RGB delta rejected");
    frame.pair_format=PLZ_PAIR_709;
    for(int flags:{int(PLZ_DELTA),PLZ_DELTA|PLZ_FULL|PLZ_TEN,0}){
        frame.pair_format=PLZ_PAIR_709|(flags&(PLZ_FULL|PLZ_TEN));
        frame.delta_flags=flags&PLZ_DELTA;
        std::memset(frame.output,0x55,frame.output_bytes);
        if(frame.run(&frame,0,tick)!=PLZ_REFINE_APPLIED || graph.inFlight())fail("YUV projection dispatch");
        if(flags && reinterpret_cast<unsigned char*>(frame.output)[plz_result_bytes(&frame)]!=0x55)
            fail("delta projection wrote beyond its result span");
    }
    CHECK(agcDestroyFence(fence));
    CHECK(agcDestroyCommandBuffer(cmd));
    CHECK(agcDestroyBuffer(arena));
    CHECK(agcDestroyBuffer(model));
    std::printf("OpenAGC validated 14 frames of %d dispatches at %dx%d\n",layout.passes,w,h);
}

// The generic runtime still performs real uploads and records real
// transitions. Count model writes separately from per-frame input writes.
static thread_local bool preparing=false;
static bool failUpload=false;
static unsigned uploads=0,acquisitions=0;
static AgcBuffer tracked=nullptr;
extern "C" int32_t __real_agcWriteBuffer(AgcBuffer,uint64_t,const void*,uint64_t);
extern "C" int32_t __wrap_agcWriteBuffer(AgcBuffer dst,uint64_t offset,const void *data,uint64_t bytes){
    if(preparing){
        ++uploads;
        if(failUpload)return AGC_ERROR_INVALID_STATE;
        tracked=dst;
    }
    return __real_agcWriteBuffer(dst,offset,data,bytes);
}
extern "C" int32_t __real_agcCmdTransitionResources(AgcCommandBuffer,uint32_t,const AgcResourceTransition*);
extern "C" int32_t __wrap_agcCmdTransitionResources(AgcCommandBuffer cmd,uint32_t n,const AgcResourceTransition *t){
    for(uint32_t i=0;i<n;i++)if(tracked && t[i].buffer==tracked)++acquisitions;
    return __real_agcCmdTransitionResources(cmd,n,t);
}

// Exercise actual per-decoder bindings against the command validator.
// All file changes here are confined to the generated test assets.
static void checkResize(const AgcShaderReflection& ref){
    const char *model=PLZ_ANVIL_ASSET_ROOT "/anvil-m.bin";
    const char *hidden=PLZ_ANVIL_ASSET_ROOT "/anvil-m.saved";
    std::ofstream asset(PLZ_ANVIL_ASSET_ROOT "/anvil.reflection",std::ios::binary);
    asset.write(reinterpret_cast<const char*>(&ref),sizeof(ref));
    asset.close();
    if(!asset)std::exit(1);
    plz_compute frame{};
    if(!plz_agc_compute_attach(&frame))std::exit(1);
    static int64_t clock;
    auto tick=[]()->int64_t{return ++clock;};
    auto prepare=[&](int quality,int w,int h,int deadline){
        clock=0;
        preparing=true;
        int result=frame.prepare(&frame,quality,w,h,deadline,tick);
        preparing=false;
        return result;
    };
    // Ticks 1/2 precede setup, 3 follows teardown and 4 follows creation.
    // An expired cache hit must not receive another setup retry.
    const int setup=prepare(2,240,144,4);
    if(setup!=PLZ_REFINE_SESSION_READY_LATE || frame.input || frame.output || frame.end_frame)std::exit(1);
    const int cached=prepare(2,240,144,3);
    if(cached!=PLZ_REFINE_DEADLINE)std::exit(1);
    if(prepare(2,240,144,0)!=PLZ_REFINE_APPLIED || !plz_compute_matches(&frame,2,240,144))std::exit(1);
    float *input=frame.input,*output=frame.output;
    if(prepare(2,128,80,3)!=PLZ_REFINE_DEADLINE || frame.input!=input || frame.output!=output ||
       !plz_compute_matches(&frame,2,240,144))std::exit(1);
    if(std::rename(model,hidden))std::exit(1);
    for(int w:{128,64,240}){
        int h=w==128?80:w==64?48:144;
        if(prepare(2,w,h,0)!=PLZ_REFINE_APPLIED || !plz_compute_matches(&frame,2,w,h))std::exit(1);
        std::memset(frame.input,0,frame.input_bytes);
        if(frame.run(&frame,0,tick)!=PLZ_REFINE_APPLIED)std::exit(1);
    }
    // Resizes before and after the first dispatch need exactly one
    // upload and one transfer of the model to compute ownership.
    if(uploads!=1 || acquisitions!=1)std::exit(1);
    std::printf("One model upload and acquisition across three Fast sizes (%zu packed bytes)\n",
                plzanvil::Layout::plan(plz_m,240,144,256).modelBytes);
    tracked=nullptr;
    failUpload=true;
    if(prepare(1,112,96,0)!=PLZ_REFINE_UNAVAILABLE || uploads!=2)std::exit(1);
    failUpload=false;
    if(prepare(1,112,96,0)!=PLZ_REFINE_APPLIED || uploads!=3 || prepare(2,64,48,0)!=PLZ_REFINE_UNAVAILABLE ||
       !plz_compute_matches(&frame,1,112,96))std::exit(1);
    if(std::rename(hidden,model) || prepare(2,64,48,0)!=PLZ_REFINE_APPLIED || uploads!=4)std::exit(1);
    tracked=nullptr;
    // The host validator executes ownership transitions and fences only.
    // A second decoder must not change models under the first one's CPU
    // writers or readers, including after a command has finished.
    plz_compute other{};
    if(!plz_agc_compute_attach(&other))std::exit(1);
    // Pause a second decoder inside configure after it acquires the lock.
    // The first must be able to skip both preparation and dispatch without
    // needing the second decoder to finish its work.
    static std::promise<void> locked,release;
    static int ticks=0;
    auto holder=std::async(std::launch::async,[&](){
        int result=other.prepare(&other,2,64,48,100,[]()->int64_t{
            if(++ticks==2){
                locked.set_value();
                if(release.get_future().wait_for(std::chrono::seconds(5))!=std::future_status::ready)
                    std::exit(1);
            }
            return ticks;
        });
        return result;
    });
    auto lockStatus=locked.get_future().wait_for(std::chrono::seconds(5));
    if(lockStatus!=std::future_status::ready)std::exit(1);
    if(prepare(2,64,48,100)!=PLZ_REFINE_DEADLINE ||
       frame.run(&frame,100,tick)!=PLZ_REFINE_DEADLINE)std::exit(1);
    release.set_value();
    if(holder.get()!=PLZ_REFINE_APPLIED || prepare(2,64,48,0)!=PLZ_REFINE_APPLIED)std::exit(1);
    std::puts("Contended playback preparation and dispatch skipped without blocking");
    for(int quality:{1,2,int(PLZ_ANVIL_COMPACT_QUALITY)}){
        if(prepare(quality,3840,2160,0)!=PLZ_REFINE_APPLIED || !frame.end_frame ||
           !plz_compute_matches(&frame,quality,3840,2160))std::exit(1);
        frame.input[0]=0.5f;
        frame.input[frame.input_bytes/sizeof(float)-1]=0.75f;
        if(other.prepare(&other,1,112,96,0,tick)!=PLZ_REFINE_DEADLINE ||
           frame.input[0]!=0.5f || frame.input[frame.input_bytes/sizeof(float)-1]!=0.75f)std::exit(1);
        clock=0;
        if(frame.run(&frame,3,tick)!=PLZ_REFINE_DEADLINE)std::exit(1);
        frame.end_frame(&frame);
        if(frame.input || frame.output || frame.run || frame.end_frame)std::exit(1);
        if(prepare(quality,3840,2160,0)!=PLZ_REFINE_APPLIED || !frame.end_frame ||
           !frame.accepts_delta || frame.delta_flags)std::exit(1);
        frame.pair_format=PLZ_PAIR_709|PLZ_TEN;
        frame.delta_flags=PLZ_DELTA;
        if(frame.run(&frame,0,tick)!=PLZ_REFINE_APPLIED)std::exit(1);
        if(other.prepare(&other,1,112,96,0,tick)!=PLZ_REFINE_DEADLINE)std::exit(1);
        frame.end_frame(&frame);
        if(other.prepare(&other,1,112,96,0,tick)!=PLZ_REFINE_APPLIED || other.end_frame)std::exit(1);
    }
    if(prepare(PLZ_ANVIL_COMPACT_QUALITY,112,96,0)!=PLZ_REFINE_APPLIED || frame.end_frame ||
       !plz_compute_matches(&frame,PLZ_ANVIL_COMPACT_QUALITY,112,96) ||
       frame.run(&frame,0,tick)!=PLZ_REFINE_APPLIED)std::exit(1);
    // Releasing a decoder between alignment and submission must unlock
    // the arena without attempting to free the borrowed ranges.
    if(prepare(1,640,480,0)!=PLZ_REFINE_APPLIED || !frame.end_frame)std::exit(1);
    plz_agc_compute_detach(&frame);
    if(other.prepare(&other,2,240,144,0,tick)!=PLZ_REFINE_APPLIED)std::exit(1);
    plz_agc_compute_detach(&other);
    // The last detach releases the device and its model. A new client
    // must acquire fresh storage even for the same quality and size.
    unsigned before=uploads;
    if(!plz_agc_compute_attach(&frame) || prepare(2,240,144,0)!=PLZ_REFINE_APPLIED ||
       uploads!=before+1 || frame.run(&frame,0,tick)!=PLZ_REFINE_APPLIED)std::exit(1);
    plz_agc_compute_detach(&frame);
    std::puts("Mapped 4K arena, timeout retirement, decoder exclusion and early detach passed");
    std::puts("ANVIL resize, timeout, model reuse and failed switch recovery passed");
}

int main(int argc,char **argv){
    if(argc!=5 && argc!=6)return 2;
    plz_compute attached{};
    if(!plz_agc_compute_attach(&attached) || !attached.owner || !attached.prepare || !attached.release ||
       !attached.accepts_yuv || !attached.accepts_delta)
        return 1;
    plz_agc_compute_detach(&attached);
    if(attached.owner || attached.prepare || attached.release || attached.accepts_yuv || attached.accepts_delta)return 1;
    auto binary=load(argv[1]);
    AgcShaderReflection ref{};
    static_assert(sizeof(ref)==sizeof(pleazyng_anvil_reflection_bytes));
    std::memcpy(&ref,pleazyng_anvil_reflection_bytes,sizeof(ref));
    if(ref.stage!=kAgcShaderStageCs || ref.local_size_x!=16 || ref.local_size_y!=4 ||
       ref.local_size_z!=1 || ref.descriptor_mapping_count!=4)return 1;
    AgcDeviceDesc deviceDesc=AGC_DEVICE_DESC_INIT;
    AgcDevice device=nullptr;
    CHECK(agcCreateDevice(&deviceDesc,&device));
    AgcQueueDesc queueDesc=AGC_QUEUE_DESC_INIT;
    queueDesc.type=kAgcQueueCompute;
    AgcQueue queue=nullptr;
    CHECK(agcCreateQueue(device,&queueDesc,&queue));
    plzanvil::Pipeline pipeline;
    if(pipeline.open(device,binary.data(),binary.size(),&ref,sizeof(ref)-1)!=AGC_ERROR_INVALID_ARGUMENT)
        return 1;
    auto wrong=ref;
    wrong.address32_hi^=1;
    if(pipeline.open(device,binary.data(),binary.size(),&wrong,sizeof(wrong))!=AGC_ERROR_NOT_SUPPORTED ||
       pipeline.get())return 1;
    CHECK(pipeline.open(device,binary.data(),binary.size(),&ref,sizeof(ref)));
    const plz_spec *specs[]={&plz_s,&plz_m,&plz_l};
    for(int i=0;i<3;i++){
        const auto& spec=*specs[i];
        const int quality=i==0?1:i==1?2:PLZ_ANVIL_COMPACT_QUALITY;
        run(device,queue,pipeline.get(),spec,quality,argv[i+2],112,96);
        run(device,queue,pipeline.get(),spec,quality,argv[i+2],3840,2160);
    }
    CHECK(pipeline.close());
    CHECK(agcDestroyQueue(queue));
    CHECK(agcDestroyDevice(device));
    checkResize(ref);
    // Only export the exact reflection accepted with this binary and all models.
    if(argc==6){
        std::ofstream file(argv[5],std::ios::binary|std::ios::trunc);
        file.write(reinterpret_cast<const char*>(&ref),sizeof(ref));
        file.close();
        if(!file)return 1;
    }
}
