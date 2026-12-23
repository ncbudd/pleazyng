// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/anvil.hpp"
#include <assert.h>

// Unpacked ONNX float32 evaluation with reflect padding, Conv, ConvTranspose,
// Add, ReLU and final crop. Compare samples and sums over every output value.
static const struct {double total;float sample[10];} reference[]={
    {-386.7659166462827, {-0.00424935, 0.20071144, 0.24933681, -0.09012111, 0.11302287, -0.19616874, 0.04823956, 0.17176455, -0.18411432, -0.09600344}},
    {71.78104560357497, {-0.02751209, -0.22709288, -0.09834728, -0.14055696, -0.18598188, -0.12725779, -0.11755954, 0.01345932, -0.00971424, 0.1853326}},
    {-630136.1123301067, {-0.02457833, 0.05531745, -0.19453602, -0.25382233, -0.44926864, -0.225952, 0.12636682, 0.12643994, 0.07614957, -0.27871352}},
    {49855.73487301871, {0.00754193, -0.13103715, -0.01353672, 0.07397006, 0.08071776, 0.13820687, -0.21403964, 0.08158736, -0.13841785, 0.08522125}},
    {594112.101362469, {0.03548555, 0.02721745, 0.07132277, 0.09096674, 0.07973902, -0.05791701, -0.0169002, 0.07671864, -0.01485605, 0.05622431}},
    {617105.1161972822, {-0.02557934, 0.07258146, 0.01510522, -0.07751032, 0.11876026, 0.13185181, -0.04434382, 0.10767335, 0.20476957, -0.02013627}},
};

static void check(plz_anvil *a,int w,int h,int tw,int th,int which){
    int pw=(w+15)&~15,ph=(h+15)&~15,halo=a->spec->halo;
    assert(plz_anvil_size(a,tw,th));
    int count=0;
    double total=0;
    for(int top=0;top<ph;){
        plz_window r=plz_tile(top,th,ph,halo);
        for(int left=0;left<pw;){
            plz_window c=plz_tile(left,tw,pw,halo);
            for(int y=0;y<th;y++)for(int x=0;x<tw;x++){
                int index=(plz_reflect(r.origin+y,h)*w+plz_reflect(c.origin+x,w))*6;
                float *p=a->arena+((y+1)*(tw+2)+x+1)*6;
                for(int k=0;k<6;k++)p[k]=((index+k)*27%251)/250.f;
            }
            plz_anvil_run(a);
            for(int y=r.first;y<h && y<r.end;y++)for(int x=c.first;x<w && x<c.end;x++){
                const float *p=a->arena+a->output+((y-r.origin+1)*(tw+2)+x-c.origin+1)*3;
                for(int k=0;k<3;k++){
                    int i=(y*w+x)*3+k,step=w*h*3/10+1;
                    if(i%step==0)assert(fabsf(p[k]-reference[which].sample[i/step])<.00015f);
                    total+=p[k];
                    count++;
                }
            }
            left=c.end;
        }
        top=r.end;
    }
    assert(count==w*h*3 && fabs(total-reference[which].total)<count*.000001);
}
int main(int argc,char **argv){
    assert(argc==3);
    int required=AV_CPU_FLAG_AVX2|AV_CPU_FLAG_FMA3;
    if((av_get_cpu_flags()&required)!=required){
        puts("ANVIL reference requires AVX2 and FMA3");
        return 0;
    }
    plz_anvil a={0};
    assert(!plz_anvil_open(&a,&plz_s,"/dev/null"));
    for(int i=0;i<2;i++){
        assert(!plz_anvil_open(&a,i?&plz_m:&plz_s,argv[2-i]));
        assert(plz_anvil_open(&a,i?&plz_m:&plz_s,argv[i+1]));
        assert(!plz_anvil_size(&a,102,94));
        check(&a,102,94,112,96,i);
        int64_t start=av_gettime_relative();
        check(&a,1920,1080,1920,1088,2+i);
        printf("ANVIL-%c 1920x1080 reference OK in %lld ms\n",i?'M':'S',
               (long long)((av_gettime_relative()-start)/1000));
        check(&a,1920,1080,1344,1088,2+i);
        start=av_gettime_relative();
        check(&a,3840,2160,1920,1088,4+i);
        printf("ANVIL-%c 3840x2160 reference OK in %lld ms\n",i?'M':'S',
               (long long)((av_gettime_relative()-start)/1000));
        if(a.pool)avpriv_slicethread_free(&a.pool);
        check(&a,102,94,112,96,i);
        plz_anvil_free(&a);
    }
}
