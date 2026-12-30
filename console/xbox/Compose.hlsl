// SPDX-License-Identifier: GPL-3.0-or-later
// One dispatch per picture, one thread per 2x2 tile. Source planes contain
// unshifted 10-bit samples. The destination is limited-range BT.2020 PQ P010 or BT.709 NV12.
Buffer<uint> basePlane : register(t0);
Buffer<uint> extraPlane : register(t1);
Buffer<float> lut : register(t2);
Buffer<float> transfer : register(t3);
RWBuffer<uint> pixels : register(u0);

int layer(int plane,int2 pos,int2 size,int scale) {
    if (!scale) return 0;
    int2 dims=size/scale;
    int start=plane ? dims.x*dims.y*(plane+3) : 0;
    if (scale==1) return extraPlane[start+pos.y*dims.x+pos.x]&1023;
    int2 delta=4*(pos&1)+(plane?int2(lut[27],lut[28]):int2(0,-2));
    int2 xy=pos/2;
    int2 nb=clamp(xy+int2(delta.x<0?-1:1,delta.y<0?-1:1),int2(0,0),dims-1);
    delta=abs(delta);
    int top=start+xy.y*dims.x, bottom=start+nb.y*dims.x;
    int a=(8-delta.x)*extraPlane[top+xy.x]+delta.x*extraPlane[top+nb.x];
    int b=(8-delta.x)*extraPlane[bottom+xy.x]+delta.x*extraPlane[bottom+nb.x];
    return (((8-delta.y)*a+delta.y*b+32)>>6)&1023;
}
float mapped(int c,int code,int residual,float3 basis) {
    int start=32+3264*c;
    float v=lut[start+code];
    int piece=(int)lut[start+2048+code];
    [branch] if(piece>=0) {
        int co=start+3072+piece*21;
        float a=basis.x,b=basis.y,d=basis.z;
        float fields[7]={a,b,d,a*b,a*d,b*d,a*b*d};
        [unroll] for(int i=0;i<7;i++) {
            float f=fields[i];
            v+=f*(lut[co+i]+f*(lut[co+i+7]+f*lut[co+i+14]));
        }
    }
    v=clamp(v,lut[21+c]/1024.0,lut[24+c]/1024.0)+lut[start+1024+residual];
    return min(floor(1024*saturate(v)+0.5),1023.0)/1024.0-lut[18+c];
}
float3 mat(int i,float3 x) {
    return float3(dot(float3(lut[i],lut[i+1],lut[i+2]),x),
                  dot(float3(lut[i+3],lut[i+4],lut[i+5]),x),
                  dot(float3(lut[i+6],lut[i+7],lut[i+8]),x));
}
float3 curve(float3 x,int span,int start) {
    int3 p=(int3)(span*saturate(x)+0.5);
    return float3(transfer[start+p.x],transfer[start+p.y],transfer[start+p.z]);
}
[numthreads(8,8,1)]
void main(uint3 tid:SV_DispatchThreadID) {
    int2 dim=int2(lut[29],lut[30]),tile=(int2)tid.xy;
    if(any(tile>=dim/2))return;
    int area=dim.x*dim.y,uv=tile.y*(dim.x/2)+tile.x;
    int cb=basePlane[area+uv]&1023,cr=basePlane[area+area/4+uv]&1023;
    int y0=tile.y*2*dim.x+tile.x*2;
    int4 luma=int4(basePlane[y0],basePlane[y0+1],basePlane[y0+dim.x],basePlane[y0+dim.x+1])&1023;
    int avg=(luma.x+luma.y+luma.z+luma.w+2)/4;
    float3 low=float3(lut[21],lut[22],lut[23]),high=float3(lut[24],lut[25],lut[26]);
    float3 basis=clamp(float3(avg,cb,cr),low,high)/1024.0;
    int scale=(int)lut[31];
    int route=(int)lut[32+3*3264];
    bool sdr=route!=0;
    float u=(cb-512)/896.0, v=(cr-512)/896.0;
    [branch] if(route!=2) {
        u=mapped(1,cb,layer(1,tile,dim/2,scale),basis);
        v=mapped(2,cr,layer(2,tile,dim/2,scale),basis);
    }
    float2 chroma=0;
    [unroll] for(int k=0;k<4;k++){
        int2 coord=tile*2+int2(k%2,k/2);
        float3 rgb;
        [branch] if(route==2) {
            float y=(luma[k]-64)/876.0;
            rgb=curve(float3(y+1.4746*v,y-.164553*u-.571353*v,y+1.8814*u),4096,0);
        } else {
            basis.x=clamp((float)luma[k],low.x,high.x)/1024.0;
            float y=mapped(0,luma[k],layer(0,coord,dim,scale),basis);
            float3 light=curve(mat(0,float3(y,u,v)),4096,0);
            rgb=mat(9,light);
        }
        if(sdr) {
            float3 lin=saturate(float3(dot(rgb,float3(1.660491,-.587641,-.072850)),
                                       dot(rgb,float3(-.124550,1.132900,-.008350)),
                                       dot(rgb,float3(-.018151,-.100579,1.118730))));
            float peak=max(lin.r,max(lin.g,lin.b));
            float gain=transfer[4097+65537+(int)(65536*sqrt(peak)+.5)];
            float3 video=curve(sqrt(saturate(lin*gain)),65536,4097+2*65537);
            float y709=dot(video,float3(.2126,.7152,.0722));
            pixels[coord.y*dim.x+coord.x]=(uint)(16.5+219*y709);
            chroma+=video.zx-y709;
        } else {
            float3 pq=curve(sqrt(saturate(rgb)),65536,4097);
            float l=dot(pq,float3(.2627,.6780,.0593));
            pixels[coord.y*dim.x+coord.x]=((uint)(64.5+876*l))<<6;
            chroma+=pq.zx-l;
        }
    }
    uint2 codes=sdr?(uint2)(128.5+56*chroma/float2(1.8556,1.5748)):
        ((uint2)clamp(512.5+224*chroma/float2(1.8814,1.4746),0.0,1023.0))<<6;
    pixels[area+2*uv]=codes.x;
    pixels[area+2*uv+1]=codes.y;
}
