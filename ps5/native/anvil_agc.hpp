// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "anvil_gpu_layout.hpp"
#include "anvil_compute.h"
#include <openagc/runtime.h>
#include <cstring>

namespace plzanvil {
// One pipeline per device for all three models. Keep it alive through the last
// queue drain. The installed device supplies its own address32 window.
class Pipeline {
    AgcShader shader=nullptr;
    AgcComputePipeline handle=nullptr;
public:
    Pipeline()=default;
    Pipeline(const Pipeline&)=delete;
    Pipeline& operator=(const Pipeline&)=delete;
    AgcComputePipeline get()const{return handle;}
    int32_t open(AgcDevice device,const void *code,size_t bytes,const void *metadata,size_t length){
        if(shader || handle)return AGC_ERROR_INVALID_STATE;
        if(!device || !code || !bytes || bytes>16*1024*1024 ||
           !metadata || length!=sizeof(AgcShaderReflection))return AGC_ERROR_INVALID_ARGUMENT;
        AgcShaderReflection ref{};
        std::memcpy(&ref,metadata,sizeof(ref));
        if(ref.stage!=kAgcShaderStageCs || ref.local_size_x!=16 || ref.local_size_y!=4 ||
           ref.local_size_z!=1 || ref.descriptor_mapping_count!=4 ||
           ref.push_constant_size!=sizeof(Dispatch::params))return AGC_ERROR_INVALID_ARGUMENT;
        uint32_t window=0;
        int32_t result=agcGetDeviceAddress32High(device,&window);
        if(result!=AGC_OK)return result;
        if(ref.address32_hi!=window)return AGC_ERROR_NOT_SUPPORTED;
        AgcShaderDesc desc=AGC_SHADER_DESC_INIT;
        desc.stage=ref.stage;desc.reflection=&ref;
        desc.code=code;desc.code_size=bytes;
        result=agcCreateShader(device,&desc,&shader);
        if(result!=AGC_OK)return result;
        AgcComputePipelineDesc pipe=AGC_COMPUTE_PIPELINE_DESC_INIT;
        pipe.shader=shader;
        pipe.local_size_x=ref.local_size_x;pipe.local_size_y=ref.local_size_y;
        pipe.local_size_z=ref.local_size_z;
        pipe.descriptor_mapping_count=ref.descriptor_mapping_count;
        pipe.descriptor_mappings=ref.descriptor_mappings;
        pipe.push_constant_range_count=ref.push_constant_range_count;
        pipe.push_constant_ranges=ref.push_constant_ranges;
        return agcCreateComputePipeline(device,&pipe,&handle);
    }
    int32_t close(){
        if(handle){
            int32_t result=agcDestroyComputePipeline(handle);
            if(result!=AGC_OK)return result;
            handle=nullptr;
        }
        if(shader){
            int32_t result=agcDestroyShader(shader);
            if(result!=AGC_OK)return result;
            shader=nullptr;
        }
        return AGC_OK;
    }
    ~Pipeline(){close();}
};

// Record one graph on a fresh compute command buffer. The caller uploads
// input and weights before recording, retains the pipeline and both buffers
// through the submission fence, and resets the command buffer on failure.
// Use reuse only after a completed submission with identical buffers,
// dimensions and model. The host owns input and output between frames.
// Weights and intermediate storage stay on the compute queue.
inline int32_t recordGraph(AgcCommandBuffer cmd,AgcComputePipeline pipeline,
                           AgcBuffer model,AgcBuffer arena,const plz_spec& spec,
                           int width,int height,bool reuse,int format=PLZ_PAIR_RGB,bool modelReady=false){
    const auto layout=Layout::plan(spec,width,height,256);
    if(!layout.bytes || !cmd || !pipeline || !model || !arena || model==arena)
        return AGC_ERROR_INVALID_ARGUMENT;
    const auto& input=layout.tensors[0];
    const auto& output=layout.tensors[spec.count];
    if(input.offset<output.offset+output.bytes() && output.offset<input.offset+input.bytes())
        return AGC_ERROR_INVALID_ARGUMENT;
    const size_t modelBytes=layout.modelBytes;
#define PLZ_AGC_TRY(call) do { const int32_t code=(call); if(code!=AGC_OK)return code; } while(0)
    PLZ_AGC_TRY(agcBeginCommandBuffer(cmd));
    PLZ_AGC_TRY(agcCmdBindComputePipeline(cmd,pipeline));
    auto transition=[&](AgcBuffer buffer,size_t offset,size_t size,AgcResourceUsage from,AgcResourceUsage to){
        AgcResourceTransition t=AGC_RESOURCE_TRANSITION_INIT;
        t.resource_type=kAgcResourceTypeBuffer;t.buffer=buffer;
        t.buffer_offset=offset;t.buffer_size=size;
        t.before=from;t.after=to;
        auto owner=[](AgcResourceUsage usage){
            return usage==kAgcResourceUsageUndefined || usage==kAgcResourceUsageHostRead ||
                   usage==kAgcResourceUsageHostWrite?kAgcResourceOwnerHost:kAgcResourceOwnerCompute;
        };
        t.before_owner=owner(from);
        t.after_owner=owner(to);
        return agcCmdTransitionResources(cmd,1,&t);
    };
    if(reuse){
        PLZ_AGC_TRY(transition(arena,input.offset,input.bytes(),kAgcResourceUsageHostWrite,kAgcResourceUsageShaderRead));
        PLZ_AGC_TRY(transition(arena,output.offset,output.bytes(),kAgcResourceUsageHostRead,kAgcResourceUsageShaderRead));
    }else{
        // Resizing replaces the arena. A retained model has already
        // transitioned to compute ownership on its first completed use.
        if(!modelReady)
            PLZ_AGC_TRY(transition(model,0,modelBytes,kAgcResourceUsageUndefined,kAgcResourceUsageShaderRead));
        PLZ_AGC_TRY(transition(arena,0,layout.bytes,kAgcResourceUsageUndefined,kAgcResourceUsageShaderRead));
    }
    for(int i=0;i<layout.passes;i++){
        const auto pass=layout.dispatch(spec.layers[i],format);
        const auto& out=layout.tensors[pass.tensors[2]];
        PLZ_AGC_TRY(transition(arena,out.offset,out.bytes(),kAgcResourceUsageShaderRead,kAgcResourceUsageShaderWrite));
        AgcDescriptorWrite writes[4];
        for(int j=0;j<4;j++){
            AgcDescriptorWrite binding=AGC_DESCRIPTOR_WRITE_INIT;
            binding.binding=j;binding.type=AGC_SHADER_DESCRIPTOR_STORAGE_BUFFER;
            if(j==1){
                binding.buffer=model;binding.buffer_range=modelBytes;
            }else{
                const auto& tensor=layout.tensors[pass.tensors[j?j-1:0]];
                binding.buffer=arena;binding.buffer_offset=tensor.offset;binding.buffer_range=tensor.bytes();
            }
            writes[j]=binding;
        }
        PLZ_AGC_TRY(agcCmdBindDescriptors(cmd,4,writes));
        PLZ_AGC_TRY(agcCmdPushConstants(cmd,1u<<kAgcShaderStageCs,0,sizeof(pass.params),pass.params.data()));
        PLZ_AGC_TRY(agcCmdDispatch(cmd,pass.groups[0],pass.groups[1],pass.groups[2]));
        PLZ_AGC_TRY(transition(arena,out.offset,out.bytes(),kAgcResourceUsageShaderWrite,
                   i+1==layout.passes?kAgcResourceUsageHostRead:kAgcResourceUsageShaderRead));
    }
    PLZ_AGC_TRY(transition(arena,input.offset,input.bytes(),kAgcResourceUsageShaderRead,kAgcResourceUsageHostWrite));
    PLZ_AGC_TRY(agcEndCommandBuffer(cmd));
#undef PLZ_AGC_TRY
    return AGC_OK;
}

// Single-owner compute submission. Handles and graph storage are borrowed
// through drain(). A missed frame is retired without copying its correction.
// Never recycle a command buffer or overwrite an input while the GPU owns it.
class GraphQueue {
    AgcQueue queue;
    AgcCommandBuffer cmd;
    AgcComputePipeline pipeline;
    AgcBuffer model,arena;
    AgcFence fence;
    const plz_spec& spec;
    const int w,h;
    const Layout layout;
    AgcMemory memory;
    uint8_t *mapped;
    bool modelReady;
    int recordedFormat=PLZ_PAIR_RGB;
    bool busy=false,reuse=false,recorded=false,failed=false,late=false;
    int32_t fail(int32_t code){failed=true;return code;}
    int32_t retire(float *dst,uint64_t timeoutNs,int64_t deadline=0,int64_t (*now)()=nullptr){
        if(!busy)return AGC_ERROR_INVALID_STATE;
        int32_t code=agcWaitFence(fence,timeoutNs);
        if(code!=AGC_OK){
            late=true;
            return code;
        }
        busy=false;
        modelReady=true;
        const auto& out=layout.tensors[spec.count];
        // A successful wait may return after the decoder deadline. Retire
        // the fence normally but skip the 4K readback or cache invalidation.
        const bool expired=deadline && now()>=deadline;
        if(dst && !expired){
            const size_t bytes=(recordedFormat&PLZ_DELTA)?out.bytes()/8:out.bytes();
            code=mapped && dst==static_cast<void*>(mapped+out.offset)
                ?agcInvalidateMemory(memory,out.offset,bytes)
                :agcReadBuffer(arena,out.offset,dst,bytes);
            if(code!=AGC_OK)return fail(code);
        }
        // Only the first dispatch acquires the whole arena. Subsequent
        // frames use identical bindings and host/compute transitions.
        if(!reuse){
            if((code=agcResetCommandBuffer(cmd))!=AGC_OK)return fail(code);
            recorded=false;
        }
        if((code=agcResetFence(fence))!=AGC_OK)return fail(code);
        reuse=true;
        late=false;
        return expired?AGC_ERROR_TIMEOUT:AGC_OK;
    }
public:
    GraphQueue(AgcQueue q,AgcCommandBuffer c,AgcComputePipeline p,AgcBuffer weights,AgcBuffer storage,
               AgcFence f,const plz_spec& graph,int width,int height,
               AgcMemory backing=nullptr,void *address=nullptr,bool retainedModel=false)
        :queue(q),cmd(c),pipeline(p),model(weights),arena(storage),fence(f),spec(graph),
         w(width),h(height),layout(Layout::plan(graph,width,height,256)),
         memory(backing),mapped(static_cast<uint8_t*>(address)),modelReady(retainedModel){}
    int borrow(float*& input,float*& output){
        if(!memory || !mapped || !layout.bytes || failed)return PLZ_REFINE_UNAVAILABLE;
        // A timed-out dispatch retains exclusive GPU ownership until retirement.
        if(busy && drain(0)!=AGC_OK)return PLZ_REFINE_DEADLINE;
        input=reinterpret_cast<float*>(mapped+layout.tensors[0].offset);
        output=reinterpret_cast<float*>(mapped+layout.tensors[spec.count].offset);
        return PLZ_REFINE_APPLIED;
    }
    GraphQueue(const GraphQueue&)=delete;
    GraphQueue& operator=(const GraphQueue&)=delete;
    bool inFlight()const{return busy;}
    bool modelAcquired()const{return modelReady;}
    bool healthy()const{return !failed;}
    // The graph owner must outlive the decoder binding and drain() before
    // releasing the arena. A previous overrun is polled without blocking.
    static int execute(plz_compute *frame,int64_t deadline,int64_t (*now)()){
        if(!frame || !frame->context || !now)return PLZ_REFINE_UNAVAILABLE;
        auto& graph=*static_cast<GraphQueue*>(frame->context);
        if((graph.spec.count!=36 && graph.spec.count!=46) ||
           !plz_compute_matches(frame,graph.spec.count==36?1:2,graph.w,graph.h))
            return PLZ_REFINE_UNAVAILABLE;
        if(graph.busy && graph.drain(0)!=AGC_OK)return PLZ_REFINE_DEADLINE;
        if(deadline && now()>=deadline)return PLZ_REFINE_DEADLINE;
        int32_t submitted=graph.submit(frame->input,plz_pair_bytes(frame),deadline,now,frame->pair_format|frame->delta_flags);
        if(submitted==AGC_ERROR_TIMEOUT)return PLZ_REFINE_DEADLINE;
        if(submitted!=AGC_OK)return PLZ_REFINE_UNAVAILABLE;
        // Charge upload, recording and submission against the same deadline.
        int64_t us=deadline?std::max<int64_t>(0,deadline-now()):500000;
        int32_t rc=graph.finish(frame->output,frame->output_bytes,
                                uint64_t(std::min<int64_t>(us,500000))*1000,deadline,now);
        if(rc==AGC_ERROR_TIMEOUT || graph.busy || (deadline && now()>=deadline))return PLZ_REFINE_DEADLINE;
        return rc==AGC_OK?PLZ_REFINE_APPLIED:PLZ_REFINE_UNAVAILABLE;
    }
    int32_t submit(const float *src,size_t bytes,int64_t deadline=0,int64_t (*now)()=nullptr,
                   int format=PLZ_PAIR_RGB){
        if(deadline && !now)return AGC_ERROR_INVALID_ARGUMENT;
        if(busy)return AGC_ERROR_BUSY;
        if(failed)return AGC_ERROR_INVALID_STATE;
        const auto& in=layout.tensors[0];
        const int pair=format&(PLZ_PAIR_601|PLZ_PAIR_709);
        const int flags=format^pair;
        if(!queue || !fence || !cmd || !pipeline || !model || !arena || model==arena ||
           !layout.bytes || !src ||
           (pair!=PLZ_PAIR_RGB && pair!=PLZ_PAIR_601 && pair!=PLZ_PAIR_709) ||
           (flags && !pair) || (flags&~(PLZ_DELTA|PLZ_FULL|PLZ_TEN)) ||
           ((flags&PLZ_DELTA) && !layout.fused) ||
           bytes!=plz_input_span(in.bytes(),format))return AGC_ERROR_INVALID_ARGUMENT;
        int32_t code=mapped && src==static_cast<void*>(mapped+in.offset)
            ?agcFlushMemory(memory,in.offset,bytes)
            :agcWriteBuffer(arena,in.offset,src,bytes);
        if(code!=AGC_OK)return fail(code);
        // An RGB fallback or colour matrix change alters the dispatch
        // push constants even when the buffer bindings stay the same.
        if(recorded && recordedFormat!=format){
            if((code=agcResetCommandBuffer(cmd))!=AGC_OK)return fail(code);
            recorded=false;
        }
        if(!recorded){
            code=recordGraph(cmd,pipeline,model,arena,spec,w,h,reuse,format,modelReady);
            recordedFormat=format;
            if(code!=AGC_OK)return fail(code);
            recorded=true;
        }
        // Uploading the aligned 4K pair can itself exhaust the budget.
        // Keep this executable list for the next pair without owning a fence.
        if(deadline && now()>=deadline)return AGC_ERROR_TIMEOUT;
        AgcSubmitInfo info=AGC_SUBMIT_INFO_INIT;
        info.command_buffer_count=1;info.command_buffers=&cmd;
        code=agcQueueSubmit(queue,&info,fence);
        if(code!=AGC_OK)return fail(code);
        busy=true;
        return AGC_OK;
    }
    int32_t finish(float *dst,size_t bytes,uint64_t remainingNs,
                   int64_t deadline=0,int64_t (*now)()=nullptr){
        if(!busy || late)return AGC_ERROR_INVALID_STATE;
        if((deadline && !now) || !dst || bytes!=layout.tensors[spec.count].bytes() ||
           remainingNs==AGC_RUNTIME_INFINITE_TIMEOUT)return AGC_ERROR_INVALID_ARGUMENT;
        if(!remainingNs){late=true;return AGC_ERROR_TIMEOUT;}
        return retire(dst,remainingNs,deadline,now);
    }
    int32_t drain(uint64_t timeoutNs){
        if(timeoutNs==AGC_RUNTIME_INFINITE_TIMEOUT)return AGC_ERROR_INVALID_ARGUMENT;
        return busy?retire(nullptr,timeoutNs):AGC_OK;
    }
};
}
