// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/anvil_gpu_layout.hpp"
#include "anvil_graph.hpp"
#include <cassert>
#include <cstdio>

using plzanvil::Layout;

static void check(const plz_spec& spec,int w,int h,size_t alignment){
    const auto layout=Layout::plan(spec,w,h,alignment);
    assert(layout.bytes && layout.fused && layout.passes==spec.count-1);
    assert(layout.tensors[0].bytes()==size_t(w)*h*6*sizeof(float));
    assert(layout.tensors[spec.count].bytes()==size_t(w)*h*4*sizeof(float));
    const auto& conv=spec.layers[layout.passes-1];
    const auto pass=layout.dispatch(conv);
    assert(pass.tensors[2]==spec.count && (pass.params[2][3]&4));
    assert(pass.groups[1]==1 && pass.params[1][2]==16);
    assert(spec.layers[spec.count-1].weights==conv.weights+580*4);
    std::array<int,Layout::maxTensors> last{};
    for(int i=0;i<=spec.count;i++)last[i]=i;
    for(int i=0;i<spec.count;i++){
        const auto& l=spec.layers[i];
        if(i<layout.passes){
            const auto step=layout.dispatch(l);
            assert(step.groups[0]==(w/l.w+63)/64);
            assert(step.groups[1]==(l.oc+15)/16);
            assert(step.groups[2]==h/l.h);
        }
        last[l.src]=i+1;
        if(l.skip>=0)last[l.skip]=i+1;
    }
    last[conv.src]=last[conv.skip]=spec.count;
    last[spec.count]=spec.count+1;

    size_t peak=0;
    for(int i=0;i<=spec.count;i++){
        if(i==layout.passes)continue; // Workgroup-local intermediate.
        size_t liveBytes=0;
        const auto& a=layout.tensors[i];
        assert(a.offset%alignment==0 && a.offset+a.bytes()<=layout.bytes);
        for(int j=0;j<=i;j++){
            if(j==layout.passes || last[j]<i)continue;
            const auto& b=layout.tensors[j];
            liveBytes+=b.bytes();
            assert(i==j || a.offset+a.bytes()<=b.offset || b.offset+b.bytes()<=a.offset);
        }
        peak=std::max(peak,liveBytes);
    }
    assert(layout.bytes>=peak);
    if(w==3840 && h==2160 && alignment==256){
        constexpr size_t expected=1592524800;
        assert(peak==expected && layout.bytes==peak);
    }
}

int main(){
    for(const auto* spec:{&plz_s,&plz_m}){
        assert(plzanvil::modelBufferBytes(*spec)==sizeof(float)*(spec->floats+1));
        std::array<plz_layer,Layout::maxTensors> layers{};
        std::copy_n(spec->layers,spec->count,layers.begin());
        const plz_spec shifted{layers.data(),spec->count,spec->floats};
        assert(layers[spec->count-1].k==1);
        // Changing the packed coefficients must restore separate passes.
        layers[spec->count-1].weights-=4;
        const auto separate=Layout::plan(shifted,112,96,16);
        assert(separate.bytes && !separate.fused && separate.passes==spec->count);
        layers[spec->count-1].weights+=3;
        assert(!Layout::plan(shifted,112,96,16).bytes);
        check(*spec,112,96,16);
        check(*spec,1920,1088,256);
        check(*spec,3840,2160,256);
        check(*spec,4096,2160,4096);
        assert(!Layout::plan(*spec,3840,2159,256).bytes);
        assert(!Layout::plan(*spec,3840,2160,0).bytes);
        assert(!Layout::plan(*spec,3840,2160,std::numeric_limits<size_t>::max()).bytes);
    }
    auto bad=plz_s.layers[0];
    bad.skip=1;
    const plz_spec invalid{&bad,1,plz_s.floats};
    assert(!Layout::plan(invalid,112,96,256).bytes);
    bad=plz_s.layers[0];
    bad.stride=bad.w=bad.h=2;
    assert(!Layout::plan(invalid,112,96,256).bytes);
    std::puts("ANVIL GPU layouts match the 4K liveness bound and preserve every live tensor");
}
