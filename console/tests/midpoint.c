// SPDX-License-Identifier: GPL-3.0-or-later
#include "midpoint.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

#ifdef PLZ_MIDPOINT_SCALAR
int plz_scalar_reference(const uint8_t *a,const uint8_t *b,uint8_t *out,int w,int h,int bgra) {
    return plz_midpoint(a,b,out,w,h,bgra);
}
#else
#ifdef __cplusplus
extern "C"
#endif
int plz_scalar_reference(const uint8_t *,const uint8_t *,uint8_t *,int,int,int);

static void check_rows(void) {
    uint8_t a[2048],b[2048],out[66];
    for(unsigned i=0;i<sizeof(a);i++) {
        a[i]=(uint8_t)(i*131+i/7);
        b[i]=(uint8_t)(i*17+i/19);
    }
    for(int shift=-8;shift<=8;shift++)for(unsigned w=0;w<=256;w++) {
        memset(out,77,sizeof(out));
        plz_mid_row(a+9,b+9,out+1,63,shift,w);
        assert(out[0]==77 && out[64]==77);
        for(int i=0;i<63;i++) {
            int x=9+i;
            unsigned s=a[x]+b[x],t=a[x-shift]+b[x+shift];
            assert(out[i+1]==(s*(256-w)+t*w+256)/512);
        }
    }
    for(int v=-4;v<=4;v++)for(int x=0;x<16;x++) {
        const uint8_t *p=a+6*40+x+4,*q=b+6*40+x+4;
        uint16_t costs[9];
        plz_score_row(p,q,40,1,v,costs);
        for(int u=-4;u<=4;u++)assert(costs[u+4]==plz_score(p,q,40,1,40*v+u));
    }
}

static void compare_frame(int w,int h,int rgb,int offset) {
    size_t n=rgb?(size_t)w*h*4:(size_t)w*h*3/2;
    uint8_t *a=(uint8_t*)malloc(n),*b=(uint8_t*)malloc(n);
    uint8_t *reference=(uint8_t*)malloc(n),*out=(uint8_t*)malloc(n);
    assert(a&&b&&reference&&out);
    for(size_t i=0;i<n;i++) {
        size_t x=i%w,y=i/w;
        a[i]=(uint8_t)(17*x+23*y+x*y);
    }
    for(size_t i=0;i<n;i++)b[i]=a[(n+i+offset)%n];
    clock_t start=clock();
    int ok=plz_scalar_reference(a,b,reference,w,h,rgb);
    clock_t mid=clock();
    int generated=plz_midpoint(a,b,out,w,h,rgb);
    clock_t end=clock();
    assert(generated==ok && !memcmp(out,reference,n));
    if(w==3840) {
        assert(ok);
        printf("4K NV12 scalar %.2f ms, native %.2f ms CPU, %zu bytes identical\n",
               1000.*(mid-start)/CLOCKS_PER_SEC,1000.*(end-mid)/CLOCKS_PER_SEC,n);
    }
    free(a);free(b);free(reference);free(out);
}

int main(void) {
    check_rows();
    for(int rgb=0;rgb<=1;rgb++)for(int offset=-8;offset<=8;offset++) {
        compare_frame(32,32,rgb,offset);
        compare_frame(86,54,rgb,offset);
        compare_frame(130,116,rgb,offset);
    }
    compare_frame(3840,2160,0,4);
    puts("Motion costs, blend weights, edge tiles and scalar comparison passed");
    return 0;
}
#endif
