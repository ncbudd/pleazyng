// SPDX-License-Identifier: GPL-3.0-or-later
// Headless qualification of the source-resolution compute graph.
#define GL_GLEXT_PROTOTYPES
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GL/glcorearb.h>
#include <algorithm>
#include <array>
#include <cmath>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <cstdlib>
#include <fstream>
#include <iterator>
#include <string>
#include <vector>

#include "../native/anvil_gpu_layout.hpp"
#include "anvil_graph.hpp"
#include "anvil_reference.h"
#include "../native/anvil_compute.h"
extern "C" void measure_playback(plz_compute*,int,int64_t*);
extern "C" void check_playback(plz_compute*,const char*);
extern "C" int check_anvil_feature_output(const plz_spec*,const char*,int,int,
                                            const float*,const float*);

static void require(bool ok,const char *message){
    if(ok)return;
    std::fprintf(stderr,"%s\n",message);
    std::exit(1);
}

static EGLDisplay start(EGLContext &context){
    auto devices=reinterpret_cast<PFNEGLQUERYDEVICESEXTPROC>(eglGetProcAddress("eglQueryDevicesEXT"));
    auto deviceString=reinterpret_cast<PFNEGLQUERYDEVICESTRINGEXTPROC>(eglGetProcAddress("eglQueryDeviceStringEXT"));
    require(devices && deviceString,"EGL device selection unavailable");
    std::array<EGLDeviceEXT,32> list{};
    EGLint count=0;
    require(devices(list.size(),list.data(),&count) && count>0,"No EGL render devices");
    const char *requested=std::getenv("PLZ_ANVIL_RENDER_NODE");
    for(int i=0;i<count;i++){
        auto node=deviceString(list[i],EGL_DRM_RENDER_NODE_FILE_EXT);
        if(!node || (requested && std::string(node)!=requested))continue;
        auto display=eglGetPlatformDisplay(EGL_PLATFORM_DEVICE_EXT,list[i],nullptr);
        if(display==EGL_NO_DISPLAY || !eglInitialize(display,nullptr,nullptr))continue;
        constexpr EGLint configAttrs[]={EGL_RENDERABLE_TYPE,EGL_OPENGL_BIT,EGL_SURFACE_TYPE,EGL_PBUFFER_BIT,EGL_NONE};
        constexpr EGLint contextAttrs[]={EGL_CONTEXT_MAJOR_VERSION,4,EGL_CONTEXT_MINOR_VERSION,3,
            EGL_CONTEXT_OPENGL_PROFILE_MASK,EGL_CONTEXT_OPENGL_CORE_PROFILE_BIT,EGL_NONE};
        EGLConfig config{};
        EGLint found=0;
        if(eglBindAPI(EGL_OPENGL_API) && eglChooseConfig(display,configAttrs,&config,1,&found) && found){
            context=eglCreateContext(display,config,EGL_NO_CONTEXT,contextAttrs);
            if(context!=EGL_NO_CONTEXT && eglMakeCurrent(display,EGL_NO_SURFACE,EGL_NO_SURFACE,context)){
                const auto *renderer=reinterpret_cast<const char *>(glGetString(GL_RENDERER));
                require(renderer && std::string(renderer).find("llvmpipe")==std::string::npos,"Hardware GL is required");
                std::printf("%s on %s\n",renderer,node);
                return display;
            }
            if(context!=EGL_NO_CONTEXT)eglDestroyContext(display,context);
        }
        eglTerminate(display);
    }
    require(false,"No matching EGL render node with OpenGL 4.3");
    return EGL_NO_DISPLAY;
}

static void checkStatus(GLuint id,bool shader){
    GLint ok=0;
    if(shader)glGetShaderiv(id,GL_COMPILE_STATUS,&ok);
    else glGetProgramiv(id,GL_LINK_STATUS,&ok);
    if(ok)return;
    char message[8192]{};
    if(shader)glGetShaderInfoLog(id,sizeof(message),nullptr,message);
    else glGetProgramInfoLog(id,sizeof(message),nullptr,message);
    require(false,message);
}

static GLuint compile(const char *path){
    std::ifstream file(path);
    require(bool(file),"Cannot read ANVIL compute shader");
    const std::string code{std::istreambuf_iterator<char>(file),{}};
    const char *source=code.c_str();
    const GLuint shader=glCreateShader(GL_COMPUTE_SHADER);
    glShaderSource(shader,1,&source,nullptr);
    glCompileShader(shader);
    checkStatus(shader,true);
    const GLuint program=glCreateProgram();
    glAttachShader(program,shader);
    glLinkProgram(program);
    checkStatus(program,false);
    glDeleteShader(shader);
    return program;
}

// Keep the original order until we have distinguished startup misses from
// interruptions later in the stream. Every measured frame counts.
template<class T>
static long reportCadence(char model,const char *path,const std::vector<T>& times,T budget){
    long late=0,lastMiss=0,longest=0;
    for(long i=1;i<=long(times.size());++i){
        if(times[i-1]>budget){
            ++late;
            lastMiss=i;
        }else{
            longest=std::max(longest,i-lastMiss);
        }
    }
    std::printf("ANVIL-%c 4K %s longest on-time streak %ld, last miss %ld (1-based, 0 if none)\n",
                model,path,longest,lastMiss);
    return late;
}

#ifdef PLZ_COMPARE
extern "C" {
#include <libavutil/frame.h>
const AVFrame *pair_reference(plz_compute*,int,int64_t*);
const AVFrame *pair_current(plz_compute*,int,int64_t*);
}

static double medianMs(std::vector<int64_t> values){
    std::sort(values.begin(),values.end());
    return (values[(values.size()-1)/2]+values[values.size()/2])/2000.;
}

// Compare identical motion directions in both execution orders. Time the
// entire callback, including transfers and synchronization, as dispatch.
template<class Select>
static void comparePlayback(Select select,char model,plz_compute& gpu,int64_t& dispatchUs,std::vector<int64_t>& current){
    const int n=int(current.size());
    std::vector<int64_t> reference(n),delta(n),outside(n),dispatch(n);
    // Record absolute tails separately. The p95 of paired differences
    // cannot tell us which stage produced the slowest midpoints.
    std::vector<int64_t> deviceTimes[2],hostTimes[2];
    for(int b=0;b<2;b++){
        deviceTimes[b].reserve(n);
        hostTimes[b].reserve(n);
    }
    int wins[2]={};
    auto run=std::array{pair_reference,pair_current};
    constexpr int warmup=10;
    for(int j=0;j<=n+warmup;++j){
        const int index=j-warmup-1;
        const AVFrame *pictures[2];
        int64_t total[2],device[2];
        int first=(j/2)&1;
        for(int pass=0;pass<2;pass++){
            int b=pass^first;
            select(b);
            dispatchUs=-1;
            pictures[b]=run[b](&gpu,j,&total[b]);
            device[b]=dispatchUs;
            require(!j || (dispatchUs>=0 && dispatchUs<=total[b]),"Missing playback dispatch");
        }
        // Check both directions before timing and the last result. A
        // 48 MiB comparison between timed pairs would alter cache state.
        if(j==1 || j==2 || j==n+warmup){
            const AVFrame *a=pictures[0],*b=pictures[1];
            require(a && b && a->format==AV_PIX_FMT_YUV420P10LE && b->format==a->format &&
                    a->width==3840 && a->height==2160 && b->width==3840 && b->height==2160 &&
                    a->pts==b->pts,"Mismatched 4K midpoints");
            for(int c=0;c<3;c++)for(int y=0;y<(2160>>!!c);y++)
                require(!std::memcmp(a->data[c]+y*a->linesize[c],b->data[c]+y*b->linesize[c],
                                     (3840>>!!c)*sizeof(uint16_t)),"Paired YUV samples differ");
        }
        if(index<0)continue;
        for(int b=0;b<2;b++){
            deviceTimes[b].push_back(device[b]);
            hostTimes[b].push_back(total[b]-device[b]);
        }
        reference[index]=total[0];
        current[index]=total[1];
        delta[index]=total[1]-total[0];
        dispatch[index]=device[1]-device[0];
        outside[index]=delta[index]-dispatch[index];
        wins[first]+=delta[index]<0;
    }
    for(auto f:run)f(&gpu,-1,nullptr);
    for(int b=0;b<2;b++){
        auto report=[&](const char *stage,std::vector<int64_t>& times){
            std::sort(times.begin(),times.end());
            std::printf("ANVIL-%c %s %s median %.2f ms, p95 %.2f ms\n",model,
                        b?"current":"reference",stage,(times[(n-1)/2]+times[n/2])/2000.,
                        times[(95*n-1)/100]/1e3);
        };
        report("dispatch",deviceTimes[b]);
        report("outside dispatch",hostTimes[b]);
    }
    long late=reportCadence(model,"reference midpoint",reference,int64_t(1000000/24));
    double median=medianMs(reference);
    std::sort(reference.begin(),reference.end());
    std::printf("ANVIL-%c reference over %d pairs, median %.2f ms, p95 %.2f ms, %ld late\n",
                model,n,median,reference[(95*n-1)/100]/1e3,late);
    std::printf("ANVIL-%c paired median changes (current minus reference): total %+.2f ms, "
                "dispatch %+.2f ms, outside dispatch %+.2f ms. Current faster %d/%d when first, %d/%d when second\n",
                model,medianMs(delta),medianMs(dispatch),medianMs(outside),wins[1],n/2,wins[0],n/2);
}
#endif

static int reflect(int x,int n){return x<n?x:2*n-2-x;}

static void check(GLuint program,const plz_spec &spec,GLuint weights,const char *modelPath,
                  int w,int h,int ref,char model,plz_compute *frame=nullptr,bool fuseProjection=true,
                  GLuint referenceProgram=0){
    const int pw=(w+15)&~15,ph=(h+15)&~15;
    GLint alignment=0;
    GLint64 limit=0;
    glGetIntegerv(GL_SHADER_STORAGE_BUFFER_OFFSET_ALIGNMENT,&alignment);
    glGetInteger64v(GL_MAX_SHADER_STORAGE_BLOCK_SIZE,&limit);
    require(alignment>0 && limit>0,"GPU buffer requirements unavailable");
    const auto layout=plzanvil::Layout::plan(spec,pw,ph,std::max(16,alignment),fuseProjection);
    require(layout.bytes>0,"Cannot plan ANVIL feature buffers");
    require(layout.fused==fuseProjection,"Unexpected ANVIL projection path");
    const auto& tensors=layout.tensors;
    for(int i=0;i<=spec.count;i++)
        require(tensors[i].bytes()<=size_t(limit),"GPU storage binding limit is too small for this graph");
    GLuint arena=0;
    glGenBuffers(1,&arena);
    glBindBuffer(GL_SHADER_STORAGE_BUFFER,arena);
    glBufferData(GL_SHADER_STORAGE_BUFFER,layout.bytes,nullptr,GL_DYNAMIC_COPY);
    require(glGetError()==GL_NO_ERROR,"Cannot allocate the ANVIL feature arena");
    const auto bind=[arena](GLuint index,const plzanvil::Tensor& tensor){
        glBindBufferRange(GL_SHADER_STORAGE_BUFFER,index,arena,tensor.offset,tensor.bytes());
    };
    std::vector<float> input(tensors[0].bytes()/sizeof(float));
    if(frame)std::copy_n(frame->input,input.size(),input.data());
    else for(int y=0;y<ph;y++)for(int x=0;x<pw;x++){
        const int sample=(reflect(y,h)*w+reflect(x,w))*6;
        for(int c=0;c<6;c++)input[(size_t(y)*pw+x)*6+c]=((sample+c)*27%251)/250.f;
    }

    struct Uniforms {
        GLint input,output,layer;
        explicit Uniforms(GLuint id):input(glGetUniformLocation(id,"inputShape")),
            output(glGetUniformLocation(id,"outputShape")),layer(glGetUniformLocation(id,"layer")){
            require(input>=0 && output>=0 && layer>=0,"Incompatible ANVIL uniforms");
        }
    };
    Uniforms uniforms(program);
    glBindBufferBase(GL_SHADER_STORAGE_BUFFER,1,weights);
    // Programs can assign different locations to the same uniforms.
    // Switch before starting the decoder timer and restore afterwards.
    const Uniforms current=uniforms,prior=referenceProgram?Uniforms(referenceProgram):current;
    auto select=[&](int b){
        if(!referenceProgram)return;
        glUseProgram(b?program:referenceProgram);
        uniforms=b?current:prior;
    };
    GLuint query=0;
    glGenQueries(1,&query);
    GLuint64 elapsed=0;
    const bool profile=std::getenv("PLZ_ANVIL_PROFILE")!=nullptr;
    std::vector<GLuint> timestamps(profile?layout.passes+1:0);
    if(profile)glGenQueries(timestamps.size(),timestamps.data());
    long runs=1;
    const char *target=std::getenv("PLZ_ANVIL_4K_MODEL");
    require(!target || std::string(target)=="S" || std::string(target)=="M" || std::string(target)=="L",
            "PLZ_ANVIL_4K_MODEL must be S, M or L");
    if(w==3840 && h==2160){
        if(const char *requested=std::getenv("PLZ_ANVIL_4K_RUNS")){
            char *end=nullptr;
            runs=std::strtol(requested,&end,10);
            require(end!=requested && !*end && runs>=1 && runs<=7200,
                    "PLZ_ANVIL_4K_RUNS must be between 1 and 7200");
            // Retain every model's numerical checks during a single-model soak.
            if(target && *target!=model)runs=1;
        }
    }
    // Optional graph-only diagnostic. Keep a pristine input on the GPU
    // because later passes reuse its normal arena range as scratch.
    GLuint resident=0;
    const char *mode=std::getenv("PLZ_ANVIL_RESIDENT_INPUT");
    if(runs>1 && mode && std::string(mode)=="1"){
        glGenBuffers(1,&resident);
        glBindBuffer(GL_SHADER_STORAGE_BUFFER,resident);
        glBufferData(GL_SHADER_STORAGE_BUFFER,tensors[0].bytes(),input.data(),GL_STATIC_DRAW);
        require(resident && glGetError()==GL_NO_ERROR,"Cannot allocate resident ANVIL input");
    }
    auto dispatch=[&](GLuint cachedInput,bool stamp,GLuint mappedOutput=0,int format=0){
        for(int i=0;i<layout.passes;i++){
            const auto pass=layout.dispatch(spec.layers[i],frame?frame->pair_format|frame->delta_flags:format);
            if(cachedInput && pass.tensors[0]==0)glBindBufferBase(GL_SHADER_STORAGE_BUFFER,0,cachedInput);
            else bind(0,tensors[pass.tensors[0]]);
            bind(2,tensors[pass.tensors[1]]);
            if(mappedOutput && i==layout.passes-1)glBindBufferBase(GL_SHADER_STORAGE_BUFFER,3,mappedOutput);
            else bind(3,tensors[pass.tensors[2]]);
            glUniform4iv(uniforms.input,1,pass.params[0].data());
            glUniform4iv(uniforms.output,1,pass.params[1].data());
            glUniform4iv(uniforms.layer,1,pass.params[2].data());
            if(stamp)glQueryCounter(timestamps[i],GL_TIMESTAMP);
            glDispatchCompute(pass.groups[0],pass.groups[1],pass.groups[2]);
            glMemoryBarrier(GL_SHADER_STORAGE_BARRIER_BIT);
        }
        glMemoryBarrier(GL_BUFFER_UPDATE_BARRIER_BIT);
        if(stamp)glQueryCounter(timestamps.back(),GL_TIMESTAMP);
    };
    std::vector<GLuint64> times,baseline;
    const bool compareGraph=referenceProgram && runs>1;
    // Alternate which program runs first. End on the checkout program
    // so the existing numerical checks always inspect its result.
    const auto &output=tensors[spec.count];
    std::vector<float> expected;
    for(int repetition=0;repetition<=runs;repetition++){
        const bool checkoutFirst=repetition>0 && (runs-repetition)%2!=0;
        for(int pass=0;pass<(compareGraph?2:1);pass++){
            const bool candidate=!compareGraph || (checkoutFirst?pass==0:pass==1);
            select(candidate);
            // Earlier inference may have reused this input range.
            glBindBuffer(GL_SHADER_STORAGE_BUFFER,arena);
            if(!resident)glBufferSubData(GL_SHADER_STORAGE_BUFFER,tensors[0].offset,tensors[0].bytes(),input.data());
            glFinish();
            glBeginQuery(GL_TIME_ELAPSED,query);
            dispatch(resident,candidate && profile && repetition==1);
            glEndQuery(GL_TIME_ELAPSED);
            glGetQueryObjectui64v(query,GL_QUERY_RESULT,&elapsed);
            require(glGetError()==GL_NO_ERROR,"ANVIL GPU dispatch failed");
            if(repetition)(candidate?times:baseline).push_back(elapsed);
            else if(!candidate){
                glBindBuffer(GL_SHADER_STORAGE_BUFFER,arena);
                expected.resize(output.bytes()/sizeof(float));
                glGetBufferSubData(GL_SHADER_STORAGE_BUFFER,output.offset,output.bytes(),expected.data());
                require(glGetError()==GL_NO_ERROR,"Reference graph readback failed");
            }
        }
    }
    if(compareGraph){
        long wins=0;
        for(long i=0;i<runs;++i)wins+=times[i]<baseline[i];
        const long late=reportCadence(model,"reference graph",baseline,GLuint64(1000000000/24));
        std::sort(baseline.begin(),baseline.end());
        std::printf("ANVIL-%c reference graph median %.2f ms, p95 %.2f ms, %ld late, checkout faster %ld/%ld\n",
                    model,(baseline[(runs-1)/2]+baseline[runs/2])/2e6,baseline[(95*runs-1)/100]/1e6,late,wins,runs);
    }
    glDeleteQueries(1,&query);
    if(resident)glDeleteBuffers(1,&resident);
    if(runs>1){
        const long late=reportCadence(model,"graph",times,GLuint64(1000000000/24));
        std::sort(times.begin(),times.end());
        std::printf("ANVIL-%c 4K graph over %ld runs (%s), median %.2f ms, p95 %.2f ms, %ld over 24 fps budget\n",
                    model,runs,resident?"resident input":"host upload",(times[(runs-1)/2]+times[runs/2])/2e6,times[(95*runs-1)/100]/1e6,late);
    }
    if(profile){
        GLuint64 previous=0;
        glGetQueryObjectui64v(timestamps.front(),GL_QUERY_RESULT,&previous);
        for(int i=0;i<layout.passes;i++){
            GLuint64 end=0;
            glGetQueryObjectui64v(timestamps[i+1],GL_QUERY_RESULT,&end);
            const auto &layer=spec.layers[i];
            const auto &dst=tensors[layer.dst];
            std::printf("ANVIL-%c %dx%d layer %02d k%d s%d %d→%d %dx%d %.3f ms\n",
                        model,w,h,i+1,layer.k,layer.stride,layer.ic,layer.oc,dst.w,dst.h,(end-previous)/1e6);
            previous=end;
        }
        glDeleteQueries(timestamps.size(),timestamps.data());
    }
    std::vector<float> result(output.bytes()/sizeof(float));
    glBindBuffer(GL_SHADER_STORAGE_BUFFER,arena);
    glGetBufferSubData(GL_SHADER_STORAGE_BUFFER,output.offset,output.bytes(),result.data());
    require(glGetError()==GL_NO_ERROR,"ANVIL GPU readback failed");
    if(compareGraph){
        require(expected==result,"Shader revisions differ on full 4K tensor");
        std::printf("ANVIL-%c shader revisions agree across %zu output values\n",model,result.size());
    }
    if(frame){
        std::memcpy(frame->output,result.data(),plz_result_bytes(frame));
        glDeleteBuffers(1,&arena);
        return;
    }
    if(w==102 && h==94){
        require(check_anvil_feature_output(&spec,modelPath,pw,ph,input.data(),result.data()),
                "Full GPU feature tensor differs from the CPU reference");
        std::printf("ANVIL-%c %dx%d %s projection matches full CPU tensor\n",model,w,h,
                    layout.fused?"fused":"standalone");
    }else if(ref<0){
        require(check_anvil_feature_output(&spec,modelPath,pw,ph,input.data(),result.data()),
                "GPU feature tensor differs from the CPU reference");
        std::printf("ANVIL-%c %dx%d GPU feature tensor matches CPU reference\n",model,w,h);
        std::printf("ANVIL-%c %dx%d GPU graph %.2f ms\n",model,w,h,elapsed/1e6);
        std::printf("ANVIL-%c %dx%d feature arena %.2f MiB\n",model,w,h,layout.bytes/1048576.);
        glDeleteBuffers(1,&arena);
        return;
    }
    double total=0;
    const int count=w*h*3,step=count/10+1;
    for(int y=0;y<h;y++)for(int x=0;x<w;x++)for(int c=0;c<3;c++){
        const int i=(y*w+x)*3+c;
        const float value=result[plz_rgb_index(pw,x,y,c)];
        if(i%step==0 && std::abs(value-reference[ref].sample[i/step])>=.00015f){
            std::fprintf(stderr,"ANVIL-%c %dx%d sample %d: %.8f expected %.8f\n",
                         model,w,h,i,value,reference[ref].sample[i/step]);
            std::exit(1);
        }
        total+=value;
    }
    require(std::abs(total-reference[ref].total)<count*.000001,"GPU output sum differs from the ONNX reference");
    std::printf("ANVIL-%c %dx%d GPU reference OK, %.2f ms for the graph\n",model,w,h,elapsed/1e6);
    std::printf("ANVIL-%c %dx%d feature arena %.2f MiB\n",model,w,h,layout.bytes/1048576.);
    const char *pairs=std::getenv("PLZ_ANVIL_PLAYBACK_PAIRS");
#ifdef PLZ_COMPARE
    if(target && *target!=model)pairs=nullptr;
#endif
    if(w==3840 && h==2160 && pairs){
        char *end=nullptr;
        long n=std::strtol(pairs,&end,10);
        require(end!=pairs && !*end && n>=1 && n<=7200,
                "PLZ_ANVIL_PLAYBACK_PAIRS must be between 1 and 7200");
        // Keep the ordinary GL 4.3 upload/readback benchmark available.
        // Mapped playback writes fresh aligned pairs to a directly bound buffer.
        // The graph can reuse its input range after the first pass.
        const char *option=std::getenv("PLZ_ANVIL_MAPPED_PLAYBACK");
        const bool mapped=option && std::string(option)=="1";
        GLuint io[2]={};
        float *src=input.data(),*dst=result.data();
        if(mapped){
            GLint major=0,minor=0;
            glGetIntegerv(GL_MAJOR_VERSION,&major);
            glGetIntegerv(GL_MINOR_VERSION,&minor);
            require(major>4 || (major==4 && minor>=4),"Mapped playback requires OpenGL 4.4");
            glGenBuffers(2,io);
            auto map=[](GLuint buffer,size_t bytes,GLbitfield access){
                GLbitfield flags=access|GL_MAP_PERSISTENT_BIT|GL_MAP_COHERENT_BIT;
                glBindBuffer(GL_SHADER_STORAGE_BUFFER,buffer);
                glBufferStorage(GL_SHADER_STORAGE_BUFFER,bytes,nullptr,flags|GL_CLIENT_STORAGE_BIT);
                auto data=glMapBufferRange(GL_SHADER_STORAGE_BUFFER,0,bytes,flags);
                require(data && glGetError()==GL_NO_ERROR,"Cannot map ANVIL playback buffer");
                return static_cast<float*>(data);
            };
            src=map(io[0],tensors[0].bytes(),GL_MAP_WRITE_BIT);
            dst=map(io[1],output.bytes(),GL_MAP_READ_BIT);
        }
#ifdef PLZ_COMPARE
        int64_t dispatchUs=0;
#endif
        auto run=[&](plz_compute *f){
#ifdef PLZ_COMPARE
            auto start=std::chrono::steady_clock::now();
#endif
            if(mapped){
                // The first pass is the sole consumer of the aligned pair.
                dispatch(io[0],false,io[1],f->pair_format|f->delta_flags);
                // CPU correction reads the coherent output after all writes retire.
                glFinish();
            }else{
                glBindBuffer(GL_SHADER_STORAGE_BUFFER,arena);
                glBufferSubData(GL_SHADER_STORAGE_BUFFER,tensors[0].offset,plz_pair_bytes(f),f->input);
                dispatch(0,false,0,f->pair_format|f->delta_flags);
                glBindBuffer(GL_SHADER_STORAGE_BUFFER,arena);
                glGetBufferSubData(GL_SHADER_STORAGE_BUFFER,output.offset,plz_result_bytes(f),f->output);
            }
#ifdef PLZ_COMPARE
            dispatchUs=std::chrono::duration_cast<std::chrono::microseconds>(
                std::chrono::steady_clock::now()-start).count();
#endif
            require(glGetError()==GL_NO_ERROR,"ANVIL playback dispatch failed");
            return PLZ_REFINE_APPLIED;
        };
        plz_compute compute{model=='S'?1:2,w,h,src,dst,tensors[0].bytes(),output.bytes(),&run,
            [](plz_compute *f,int64_t,int64_t (*)())->int{
                return (*static_cast<decltype(run)*>(f->context))(f);
            },nullptr,nullptr,nullptr,nullptr,1,0,1,0};
        if(mapped){
            std::copy(input.begin(),input.end(),src);
            run(&compute);
            require(std::equal(result.begin(),result.end(),dst),"Mapped ANVIL output differs from the ordinary path");
            std::printf("ANVIL-%c mapped playback matches all %zu reference values\n",model,result.size());
        }
        if(std::getenv("PLZ_ANVIL_RGB_INPUT"))compute.accepts_yuv=0;
        std::vector<int64_t> us(n);
#ifdef PLZ_COMPARE
        int64_t sanity=0;
        measure_playback(&compute,1,&sanity);
        comparePlayback(select,model,compute,dispatchUs,us);
        select(1);
#else
        measure_playback(&compute,n,us.data());
#endif
        if(mapped){
            for(GLuint buffer:io){
                glBindBuffer(GL_SHADER_STORAGE_BUFFER,buffer);
                require(glUnmapBuffer(GL_SHADER_STORAGE_BUFFER)==GL_TRUE,"ANVIL mapping became invalid");
            }
            glDeleteBuffers(2,io);
        }
        const char *path=mapped?"mapped host midpoint":"host midpoint";
        const long late=reportCadence(model,path,us,int64_t(1000000/24));
        std::sort(us.begin(),us.end());
        std::printf("ANVIL-%c 4K 10-bit %s over %ld pairs, median %.2f ms, p95 %.2f ms, %ld over 24 fps budget\n",
                    model,path,n,(us[(n-1)/2]+us[n/2])/2e3,us[(95*n-1)/100]/1e3,late);
    }
    glDeleteBuffers(1,&arena);
}

int main(int argc,char **argv){
#ifndef PLZ_COMPARE
    require(argc==5,"Usage: anvil-gpu SHADER PACKED_S PACKED_M PACKED_L");
#else
    require(argc==5 || argc==6,"Usage: anvil-gpu SHADER PACKED_S PACKED_M PACKED_L [REFERENCE_SHADER]");
    const char *pairs=std::getenv("PLZ_ANVIL_PLAYBACK_PAIRS");
    char *end=nullptr;
    long count=pairs?std::strtol(pairs,&end,10):0;
    if(argc==6 && !pairs){
        const char *runs=std::getenv("PLZ_ANVIL_4K_RUNS");
        require(runs && std::strtol(runs,nullptr,10)>1,
                "Shader comparison requires at least two 4K runs or four playback pairs");
    }else require(count>=4 && count<=7200 && count%4==0 && end && !*end,
                  "Comparison requires PLZ_ANVIL_PLAYBACK_PAIRS divisible by four (4-7200)");
#endif
    EGLContext context=EGL_NO_CONTEXT;
    auto display=start(context);
    GLuint program=compile(argv[1]);
    GLuint previous=argc==6?compile(argv[5]):0;
    glUseProgram(program);
    const plz_spec *specs[]={&plz_s,&plz_m,&plz_l};
    const int qualities[]={1,2,PLZ_ANVIL_COMPACT_QUALITY};
    const char models[]={'S','M','L'};
    for(int i=0;i<3;i++){
        const auto &spec=*specs[i];
        std::vector<float> weights(spec.floats);
        std::ifstream file(argv[i+2],std::ios::binary);
        require(bool(file.read(reinterpret_cast<char *>(weights.data()),weights.size()*sizeof(float))) &&
                file.peek()==std::char_traits<char>::eof(),"Invalid packed ANVIL weights");
        const auto layout=plzanvil::Layout::plan(spec,112,96,256);
        require(layout.bytes>0,"Invalid model layout");
        std::vector<float> packed(layout.modelBytes/sizeof(float));
        layout.packWeights(spec,weights.data(),packed.data());
        GLuint buffer=0;
        glGenBuffers(1,&buffer);
        glBindBuffer(GL_SHADER_STORAGE_BUFFER,buffer);
        glBufferData(GL_SHADER_STORAGE_BUFFER,layout.modelBytes,packed.data(),GL_STATIC_DRAW);
        struct Context {GLuint program,weights;const plz_spec *spec;const char *modelPath;}
            ctx{program,buffer,&spec,argv[i+2]};
        std::vector<float> src(112*96*6),dst(112*96*3);
        plz_compute frame{qualities[i],112,96,src.data(),dst.data(),src.size()*sizeof(float),
                          dst.size()*sizeof(float),&ctx,
            [](plz_compute *f,int64_t,int64_t (*)())->int{
                auto& c=*static_cast<Context*>(f->context);
                check(c.program,*c.spec,c.weights,c.modelPath,f->width,f->height,0,
                      f->quality==1?'S':f->quality==2?'M':'L',f);
                return PLZ_REFINE_APPLIED;
            },nullptr,nullptr,nullptr,nullptr,1,0,1,0};
        check_playback(&frame,argv[i+2]);
        const int smallRef=i<2?i:6,hdRef=i<2?2+i:7,uhdRef=i<2?4+i:8;
        check(program,spec,buffer,argv[i+2],102,94,smallRef,models[i]);
        check(program,spec,buffer,argv[i+2],102,94,smallRef,models[i],nullptr,false);
        // The deepest feature map has one row and one column. All
        // quads must participate even when most stores are masked.
        check(program,spec,buffer,argv[i+2],16,16,-1,models[i]);
        // Exercise the internal 64-pixel seam and a stride-two row ending
        // exactly at a tile boundary, without reflection padding.
        check(program,spec,buffer,argv[i+2],128,64,-1,models[i]);
        check(program,spec,buffer,argv[i+2],240,144,-1,models[i]);
        check(program,spec,buffer,argv[i+2],1920,1080,hdRef,models[i]);
        check(program,spec,buffer,argv[i+2],3840,2160,uhdRef,models[i],nullptr,true,previous);
        glDeleteBuffers(1,&buffer);
    }
    if(previous)glDeleteProgram(previous);
    glDeleteProgram(program);
    eglMakeCurrent(display,EGL_NO_SURFACE,EGL_NO_SURFACE,EGL_NO_CONTEXT);
    eglDestroyContext(display,context);
    eglTerminate(display);
}
