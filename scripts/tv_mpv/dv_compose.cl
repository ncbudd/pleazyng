// SPDX-License-Identifier: GPL-3.0-or-later
// OpenCL 1.1. One work item owns a 2x2 tile, including its chroma sample.
// Matrices, table offsets and coefficients are packed in dv_opencl.h.
inline int el_sample(global const ushort *src,int offset,int w,int h,int x,int y,int scale,int2 phase) {
    if (!scale) return 0;
    if (scale==1) return src[offset+y*w+x]&1023;
    int i=x/2,j=y/2,dx=4*(x&1)+phase.x,dy=4*(y&1)+phase.y;
    int a=clamp(i+(dx<0?-1:1),0,w-1),b=clamp(j+(dy<0?-1:1),0,h-1);
    dx=abs(dx);dy=abs(dy);
    int top=(8-dx)*src[offset+j*w+i]+dx*src[offset+j*w+a];
    int bottom=(8-dx)*src[offset+b*w+i]+dx*src[offset+b*w+a];
    return (((8-dy)*top+dy*bottom+32)>>6)&1023;
}
inline float component(global const float *t,int c,int v,float3 input_value,int el) {
    global const float *lut=t+32+3264*c;
    float mapped=lut[v];
    int piece=(int)lut[2048+v];
    if (piece>=0) {
        global const float *co=lut+3072+piece*21;
        float x=input_value.x,y=input_value.y,z=input_value.z;
        float basis[7]={x,y,z,x*y,x*z,y*z,x*y*z};
        for (int j=0;j<7;j++) {
            float f=basis[j];
            mapped+=f*(co[j]+f*(co[7+j]+f*co[14+j]));
        }
    }
    return clamp(clamp(mapped,t[21+c]/1024.f,t[24+c]/1024.f)+lut[1024+el],0.f,1.f)-t[18+c];
}
inline int3 idx(float3 v) {
    return convert_int3(clamp(v,0.f,1.f)*4096.f+.5f);
}
inline float3 lookup(global const float *data,int3 i) {
    return (float3)(data[i.x],data[i.y],data[i.z]);
}
inline float3 transform3(global const float *m,float3 v) {
    return (float3)(dot(vload3(0,m),v),dot(vload3(1,m),v),dot(vload3(2,m),v));
}
kernel void dv_compose(global const ushort *bl,global const ushort *el,global ushort *out,
                       global const float *t,int scale) {
    int i=get_global_id(0),j=get_global_id(1),w=get_global_size(0)*2,h=get_global_size(1)*2;
    int uv=j*(w/2)+i,us=w*h,vs=us+us/4,ew=scale==2?w/2:w,eh=scale==2?h/2:h;
    int cb=bl[us+uv],cr=bl[vs+uv];
    int2 phase=convert_int2(vload2(0,t+27));
    int u=el_sample(el,ew*eh,ew/2,eh/2,i,j,scale,phase);
    int v=el_sample(el,ew*eh+ew*eh/4,ew/2,eh/2,i,j,scale,phase);
    float2 chroma=0;
    int3 low=convert_int3(vload3(7,t)),high=convert_int3(vload3(8,t));
    for (int k=0;k<4;k++) {
        int x=2*i+(k&1),y=2*j+k/2,s=y*w+x;
        int3 code=clamp((int3)(bl[s],cb,cr),low,high);
        float3 bp=convert_float3(code)/1024.f;
        float3 nl=(float3)(component(t,0,code.x,bp,el_sample(el,0,ew,eh,x,y,scale,(int2)(0,-2))),
                           component(t,1,code.y,bp,u),component(t,2,code.z,bp,v));
        float3 light=lookup(t+9824,idx(transform3(t,nl)));
        float3 pq=lookup(t+9824+4097,idx(sqrt(max(transform3(t+9,light),0.f)*.0001f)));
        float l=dot(pq,(float3)(.2627f,.6780f,.0593f));
        out[s]=(ushort)(64.5f+876*l);
        chroma+=pq.zx-l;
    }
    out[us+uv]=(ushort)(512.5f+224*chroma.x/1.8814f);
    out[vs+uv]=(ushort)(512.5f+224*chroma.y/1.4746f);
}
