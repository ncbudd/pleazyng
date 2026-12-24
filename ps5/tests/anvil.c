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

static void checked_size_math(void){
    size_t out;
    assert(plz_size_mul(16,96,&out) && out==1536);
    assert(plz_size_add(SIZE_MAX-5,5,&out) && out==SIZE_MAX);
    assert(!plz_size_add(SIZE_MAX,1,&out));
    assert(!plz_size_mul(SIZE_MAX,2,&out));
}

// Independently verify each read against the live producer rows at every
// supported height. Catch premature ring reuse even on hosts without AVX2.
static void schedule(const plz_spec *spec){
    plz_anvil a={.spec=spec};
    for(int h=16;h<=2160;h+=16){
        assert(plz_anvil_plan(&a,4096,h));
        size_t bytes=0;
        for(int i=0;i<=spec->count;i++){
            bytes+=(size_t)(1+a.lines[i].lines)*a.lines[i].pitch*sizeof(float);
            assert(a.stop[a.steps][i]==a.lines[i].height);
        }
        assert(bytes<=(512u<<20));
        for(int step=1;step<=a.steps;step++){
            int *end=a.stop[step],*begin=a.stop[step-1];
            for(int i=1;i<=spec->count;i++){
                const plz_layer *l=&a.bound[i-1];
                assert(end[i]>=begin[i]);
                if(end[i]==begin[i])continue;
                int first=l->k==2?begin[i]/2:begin[i]*l->stride-l->k/2;
                int last=l->k==2?(end[i]-1)/2:(end[i]-1)*l->stride+l->k/2;
                if(first<0)first=0;
                assert(first>=end[l->src]-a.lines[l->src].lines);
                assert(last<end[l->src] || end[l->src]==a.lines[l->src].height);
                if(l->skip>=0){
                    assert(begin[i]>=end[l->skip]-a.lines[l->skip].lines);
                    assert(end[i]<=end[l->skip]);
                }
            }
        }
    }
}
static void check(plz_anvil *a,int w,int h,int which){
    int pw=(w+15)&~15,ph=(h+15)&~15;
    assert(plz_anvil_size(a,pw,ph));
    int count=0;
    double total=0;
    for(int batch=1;batch<=a->steps;batch++){
        const int *begin=a->stop[batch-1],*end=a->stop[batch];
        for(int y=begin[0];y<end[0];y++){
            float *row=plz_anvil_write_row(a,0,y,6)+6;
            for(int x=0;x<pw;x++){
                int index=(plz_reflect(y,h)*w+plz_reflect(x,w))*6;
                for(int k=0;k<6;k++)row[x*6+k]=((index+k)*27%251)/250.f;
            }
        }
        assert(plz_anvil_run(a,batch,0));
        assert(!(begin[a->output]&1) && !(end[a->output]&1));
        for(int y=begin[a->output];y<h && y<end[a->output];y++){
            const float *row=plz_anvil_row(a,a->output,y);
            for(int x=0;x<w;x++){
                const float *p=row+(x+1)*3;
                for(int k=0;k<3;k++){
                    int i=(y*w+x)*3+k,step=w*h*3/10+1;
                    if(i%step==0)assert(fabsf(p[k]-reference[which].sample[i/step])<.00015f);
                    total+=p[k];
                    count++;
                }
            }
        }
    }
    assert(count==w*h*3 && fabs(total-reference[which].total)<count*.000001);
}
int main(int argc,char **argv){
    assert(argc==3);
    checked_size_math();
    schedule(&plz_s);schedule(&plz_m);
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
        assert(a.transforms && a.scratch);
        // Both graphs have a full-width 16-to-16 stage after the input.
        assert(a.spec->layers[1].ic==16 && a.spec->layers[1].oc==16 && a.win[1]);
        for(int j=0;j<a.spec->count;j++)
            assert((a.win[j]!=NULL)==plz_tiled(&a.spec->layers[j]));
        assert(!plz_anvil_size(&a,102,94));
        check(&a,102,94,i);
        int64_t start=av_gettime_relative();
        check(&a,1920,1080,2+i);
        printf("ANVIL-%c 1920x1080 reference OK in %lld ms\n",i?'M':'S',
               (long long)((av_gettime_relative()-start)/1000));
        check(&a,1920,1080,2+i); // Reuse rings without clearing valid interior data.
        start=av_gettime_relative();
        check(&a,3840,2160,4+i);
        printf("ANVIL-%c 3840x2160 reference OK in %lld ms\n",i?'M':'S',
               (long long)((av_gettime_relative()-start)/1000));
        if(a.pool)avpriv_slicethread_free(&a.pool);
        check(&a,102,94,i);
        // Low memory must leave the original direct convolution usable.
        memset(a.win,0,sizeof(a.win));
        check(&a,102,94,i);
        plz_anvil_free(&a);
    }
}
