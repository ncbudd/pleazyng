// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/anvil.hpp"
#include <assert.h>
int main(int argc,char **argv){
    assert(argc==2);
    int required=AV_CPU_FLAG_AVX2|AV_CPU_FLAG_FMA3;
    if((av_get_cpu_flags()&required)!=required){
        puts("ANVIL-S reference requires AVX2 and FMA3");
        return 0;
    }
    plz_anvil a={0};
    assert(!plz_anvil_open(&a,"/dev/null"));
    plz_anvil_free(&a);
    assert(plz_anvil_open(&a,argv[1]));
    assert(ANVIL_W==112 && ANVIL_H==64);
    for(int y=0;y<ANVIL_H;y++)for(int i=0;i<ANVIL_W*6;i++){
        int index=y*ANVIL_W*6+i;
        a.arena[((y+1)*(ANVIL_W+2)+1)*6+i]=(index*27%251)/250.f;
    }
    // Independent float32 NHWC evaluation of the pinned, unpacked ONNX
    // convolution, transpose, addition and ReLU nodes with zero padding.
    static const float reference[]={
        .04339563f,-.25453490f,.03596449f,.06761701f,-.03519303f,
        .02435991f,.02911920f,.00943248f,.03066708f,-.02287138f,
        -.06135905f,.00944645f,.08095748f,.14367144f,.13571054f
    };
    for(int pass=0;pass<2;pass++){
        if(pass && a.pool)avpriv_slicethread_free(&a.pool);
        plz_anvil_run(&a);
        double total=0;
        for(int y=0;y<ANVIL_H;y++)for(int i=0;i<ANVIL_W*3;i++){
            int index=y*ANVIL_W*3+i;
            float value=a.arena[ANVIL_OUTPUT+((y+1)*(ANVIL_W+2)+1)*3+i];
            if(index%1529==0)assert(fabsf(value-reference[index/1529])<.0001f);
            total+=value;
        }
        assert(fabs(total-116.471375)<.03);
    }
    plz_anvil_free(&a);
    puts("ANVIL-S residual matches reference in threaded and single-thread scheduling");
}
