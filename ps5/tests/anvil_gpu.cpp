// SPDX-License-Identifier: GPL-3.0-or-later
// Headless qualification of the source-resolution compute graph.
#define GL_GLEXT_PROTOTYPES
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GL/glcorearb.h>
#include <algorithm>
#include <array>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <iterator>
#include <string>
#include <vector>

#include "../native/anvil_spec.h"
#include "anvil_graph.hpp"
#include "anvil_reference.h"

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

struct Tensor {
    int w,h,channels,slot=0;
    int blocks()const{return (channels+3)/4;}
    size_t bytes()const{return size_t(w)*h*blocks()*4*sizeof(float);}
};
struct Slot {size_t bytes;int tensor;GLuint buffer=0;};

static std::vector<Slot> plan(const plz_spec &spec,std::vector<Tensor> &tensors){
    const int width=tensors.front().w,height=tensors.front().h;
    std::vector<int> last(spec.count+1);
    for(int i=0;i<spec.count;i++){
        const auto &layer=spec.layers[i];
        require(layer.ic==tensors[layer.src].channels && layer.dst==i+1,"Invalid packed layer shape");
        require(layer.k==1 ? layer.oc==3 :
                (layer.k==2 || layer.k==3) && layer.oc%16==0 && layer.weights%4==0,
                "Unsupported packed layer layout");
        last[layer.src]=i+1;
        if(layer.skip>=0)last[layer.skip]=i+1;
        tensors.push_back({width/layer.w,height/layer.h,layer.oc});
    }
    // Keep the uploaded fixture for repeated, independently timed runs.
    last[0]=spec.count+1;
    std::vector<Slot> slots{{tensors.front().bytes(),0}};
    for(int i=1;i<=spec.count;i++){
        const auto bytes=tensors[i].bytes();
        int chosen=-1;
        for(int s=0;s<int(slots.size());s++){
            if(last[slots[s].tensor]>=i)continue;
            if(chosen<0 || std::max(bytes,slots[s].bytes)-slots[s].bytes <
                           std::max(bytes,slots[chosen].bytes)-slots[chosen].bytes)
                chosen=s;
        }
        if(chosen<0){
            chosen=slots.size();
            slots.push_back({bytes,i});
        }else{
            slots[chosen].bytes=std::max(bytes,slots[chosen].bytes);
            slots[chosen].tensor=i;
        }
        tensors[i].slot=chosen;
    }
    return slots;
}

static int reflect(int x,int n){return x<n?x:2*n-2-x;}

static void check(GLuint program,const plz_spec &spec,GLuint weights,int w,int h,int ref,char model){
    const int pw=(w+15)&~15,ph=(h+15)&~15;
    std::vector<Tensor> tensors{{pw,ph,6}};
    auto slots=plan(spec,tensors);
    GLint64 limit=0;
    glGetInteger64v(GL_MAX_SHADER_STORAGE_BLOCK_SIZE,&limit);
    for(auto &slot:slots){
        require(slot.bytes<=size_t(limit),"GPU storage buffer limit is too small for this graph");
        glGenBuffers(1,&slot.buffer);
        glBindBuffer(GL_SHADER_STORAGE_BUFFER,slot.buffer);
        glBufferData(GL_SHADER_STORAGE_BUFFER,slot.bytes,nullptr,GL_DYNAMIC_COPY);
    }
    require(glGetError()==GL_NO_ERROR,"Cannot allocate ANVIL feature buffers");
    {
        std::vector<float> input(size_t(pw)*ph*8);
        for(int y=0;y<ph;y++)for(int x=0;x<pw;x++){
            const int sample=(reflect(y,h)*w+reflect(x,w))*6;
            for(int c=0;c<6;c++)input[(size_t(y)*pw+x)*8+c]=((sample+c)*27%251)/250.f;
        }
        glBindBuffer(GL_SHADER_STORAGE_BUFFER,slots.front().buffer);
        glBufferSubData(GL_SHADER_STORAGE_BUFFER,0,input.size()*sizeof(float),input.data());
    }

    const GLint inputShape=glGetUniformLocation(program,"inputShape");
    const GLint outputShape=glGetUniformLocation(program,"outputShape");
    const GLint layerAttrs=glGetUniformLocation(program,"layer");
    glBindBufferBase(GL_SHADER_STORAGE_BUFFER,1,weights);
    GLuint query=0;
    glGenQueries(1,&query);
    GLuint64 elapsed=0;
    const bool profile=std::getenv("PLZ_ANVIL_PROFILE")!=nullptr;
    std::vector<GLuint> timestamps(profile?spec.count+1:0);
    if(profile)glGenQueries(timestamps.size(),timestamps.data());
    for(int repetition=0;repetition<2;repetition++){
        glFinish();
        glBeginQuery(GL_TIME_ELAPSED,query);
        for(int i=0;i<spec.count;i++){
            const auto &layer=spec.layers[i];
            const auto &src=tensors[layer.src],&dst=tensors[layer.dst];
            glBindBufferBase(GL_SHADER_STORAGE_BUFFER,0,slots[src.slot].buffer);
            glBindBufferBase(GL_SHADER_STORAGE_BUFFER,2,slots[tensors[layer.skip<0?layer.src:layer.skip].slot].buffer);
            glBindBufferBase(GL_SHADER_STORAGE_BUFFER,3,slots[dst.slot].buffer);
            glUniform4i(inputShape,src.w,src.h,src.channels,src.blocks());
            glUniform4i(outputShape,dst.w,dst.h,dst.channels,dst.blocks());
            glUniform4i(layerAttrs,layer.k,layer.stride,layer.weights,(layer.skip>=0?1:0)|(layer.relu?2:0));
            if(profile && repetition==1)glQueryCounter(timestamps[i],GL_TIMESTAMP);
            glDispatchCompute((dst.w+63)/64,dst.h,(dst.channels+15)/16);
            glMemoryBarrier(GL_SHADER_STORAGE_BARRIER_BIT);
        }
        glMemoryBarrier(GL_BUFFER_UPDATE_BARRIER_BIT);
        if(profile && repetition==1)glQueryCounter(timestamps.back(),GL_TIMESTAMP);
        glEndQuery(GL_TIME_ELAPSED);
        glGetQueryObjectui64v(query,GL_QUERY_RESULT,&elapsed);
        require(glGetError()==GL_NO_ERROR,"ANVIL GPU dispatch failed");
    }
    glDeleteQueries(1,&query);
    if(profile){
        GLuint64 previous=0;
        glGetQueryObjectui64v(timestamps.front(),GL_QUERY_RESULT,&previous);
        for(int i=0;i<spec.count;i++){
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
    const auto &output=tensors.back();
    std::vector<float> result(output.bytes()/sizeof(float));
    glBindBuffer(GL_SHADER_STORAGE_BUFFER,slots[output.slot].buffer);
    glGetBufferSubData(GL_SHADER_STORAGE_BUFFER,0,output.bytes(),result.data());
    require(glGetError()==GL_NO_ERROR,"ANVIL GPU readback failed");
    double total=0;
    const int count=w*h*3,step=count/10+1;
    for(int y=0;y<h;y++)for(int x=0;x<w;x++)for(int c=0;c<3;c++){
        const int i=(y*w+x)*3+c;
        const float value=result[(size_t(y)*pw+x)*4+c];
        if(i%step==0 && std::abs(value-reference[ref].sample[i/step])>=.00015f){
            std::fprintf(stderr,"ANVIL-%c %dx%d sample %d: %.8f expected %.8f\n",
                         model,w,h,i,value,reference[ref].sample[i/step]);
            std::exit(1);
        }
        total+=value;
    }
    require(std::abs(total-reference[ref].total)<count*.000001,"GPU output sum differs from the ONNX reference");
    std::printf("ANVIL-%c %dx%d GPU reference OK, %.2f ms for the graph\n",model,w,h,elapsed/1e6);
    for(auto &slot:slots)glDeleteBuffers(1,&slot.buffer);
}

int main(int argc,char **argv){
    require(argc==4,"Usage: anvil-gpu SHADER PACKED_S PACKED_M");
    EGLContext context=EGL_NO_CONTEXT;
    auto display=start(context);
    GLuint program=compile(argv[1]);
    glUseProgram(program);
    for(int i=0;i<2;i++){
        const auto &spec=i?plz_m:plz_s;
        std::vector<float> weights(spec.floats);
        std::ifstream file(argv[i+2],std::ios::binary);
        require(bool(file.read(reinterpret_cast<char *>(weights.data()),weights.size()*sizeof(float))) &&
                file.peek()==std::char_traits<char>::eof(),"Invalid packed ANVIL weights");
        weights.resize((weights.size()+3)&~size_t(3));
        GLuint buffer=0;
        glGenBuffers(1,&buffer);
        glBindBuffer(GL_SHADER_STORAGE_BUFFER,buffer);
        glBufferData(GL_SHADER_STORAGE_BUFFER,weights.size()*sizeof(float),weights.data(),GL_STATIC_DRAW);
        check(program,spec,buffer,102,94,i,i?'M':'S');
        check(program,spec,buffer,1920,1080,2+i,i?'M':'S');
        check(program,spec,buffer,3840,2160,4+i,i?'M':'S');
        glDeleteBuffers(1,&buffer);
    }
    glDeleteProgram(program);
    eglMakeCurrent(display,EGL_NO_SURFACE,EGL_NO_SURFACE,EGL_NO_CONTEXT);
    eglDestroyContext(display,context);
    eglTerminate(display);
}
