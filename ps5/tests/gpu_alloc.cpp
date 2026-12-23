// SPDX-License-Identifier: GPL-3.0-or-later
// Exercise the actual patched renderer. Mock only its hardware entry points.
#include "hui_agc_batch.hpp"
#include "evo_agc_runtime.h"
#include "evo_agc_writer.h"
#include "evo_boot_log.h"
#include "evo_direct_mem.h"
#include "../native/video_textures.hpp"
#include <cassert>
#include <cstdlib>
#include <map>
#include <vector>

static std::map<void*,size_t> pool,dedicated;
static bool noPool=false,noMap=false,reject=false;
static size_t used=0;

void *evo_direct_mem_alloc_gpu(size_t bytes){
    if(noPool || used+bytes>EVO_DIRECT_MEM_POOL_BYTES)return nullptr;
    void *p=malloc(bytes);assert(p);
    used+=bytes;pool.emplace(p,bytes);return p;
}
void evo_direct_mem_free(void *p){
    used-=pool.at(p);pool.erase(p);free(p);
}
void *evo_direct_mem_map_gpu(size_t bytes,size_t *len,int64_t *phys){
    *len=0;*phys=0;
    if(noMap)return nullptr;
    constexpr size_t block=2u<<20;
    *len=(bytes+block-1)&~(block-1);
    *phys=100;
    void *p=std::aligned_alloc(block,*len);assert(p);
    dedicated.emplace(p,*len);return p;
}
void evo_direct_mem_unmap_gpu(void *p,size_t bytes,int64_t phys){
    assert(dedicated.at(p)==bytes && phys==100);
    dedicated.erase(p);free(p);
}
void evo_agc_runtime_cache_flush(const void*,size_t){}
void evo_agc_runtime_note_drop(int){}
void evo_boot_log(const char*,...){}
evo_agc_user_data_layout_t evo_agc_runtime_get_user_data_layout(int){
    evo_agc_user_data_layout_t ud{};ud.vs_count=1;return ud;
}
int evo_agc_build_tsharp_rgba8(uint32_t*,uint64_t addr,uint32_t w,uint32_t h,uint32_t pitch){
    assert(!(addr&255) && !(pitch&255) && pitch>=4*w && h);
    return reject;
}
int evo_agc_build_tsharp_r8(uint32_t*,uint64_t,uint32_t,uint32_t,uint32_t){return 0;}
int evo_agc_build_ssharp(uint32_t*,int,int){return 0;}

struct Display : evo::hui_agc::AgcBatch {
    bool update_video(unsigned handle,int w,int h,const uint8_t* src){
        return update_texture(handle,0,0,w,h,src,4*w);
    }
};
int main(){
    Display host;
    assert(host.init());
    size_t initial=used;
    std::vector<uint32_t> pixels(3840*2160,0xaa001122);
    auto *rgba=reinterpret_cast<uint8_t*>(pixels.data());
    plztv::VideoTextures video;
    for(int t=0;t<10;t++){
        for(unsigned i=0;i<4;i++){
            uint64_t tag=0xf1ee000000000000ULL|(uint64_t(i)<<32)|t;
            assert(video.upload(host,pixels.data(),1920,1080,tag));
        }
        host.end_frame();video.tick(host);
    }
    assert(dedicated.size()==16 && used==initial);
    video.clear(host);
    for(int i=0;i<3;i++)host.end_frame();
    assert(dedicated.size()==16);
    host.end_frame();assert(dedicated.empty());
    reject=true;
    assert(!host.create_texture(3840,2160,rgba) && dedicated.empty());
    reject=false;noMap=true;
    assert(host.create_texture(1920,1080,rgba) && used>initial);
    noPool=true;
    assert(!host.create_texture(1920,1080,rgba));
    noMap=false;
    assert(host.create_texture(640,480,rgba) && dedicated.size()==1);
    assert(host.create_texture(3840,2160,rgba) && dedicated.size()==2);
    host.release();
    assert(dedicated.empty() && pool.empty() && !used);
}
