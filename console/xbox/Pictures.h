// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
// FFmpeg planar HEVC -> Media Foundation P010. Reconstructed values are
// reshaped components, so they cannot be labelled BT.2020 until both RPU
// transforms have been applied. On a missing transform use the untouched BL.
struct PQTransform {
    float input[9]{},linear[9]{},offset[3]{};
    struct Transfer {
        float decode[4097],encode[65537];
        Transfer() {
            constexpr double a=2610./16384,b=2523./32,c=3424./4096,d=2413./128,e=2392./128;
            for(int i=0;i<=4096;i++) {
                double v=std::pow(i/4096.,1/b);
                decode[i]=float(std::pow(std::max(v-c,0.)/(d-e*v),1/a));
            }
            for(int i=0;i<=65536;i++) {
                // Quadratic spacing keeps more precision near black.
                double v=std::pow(i/65536.,2*a);
                encode[i]=float(std::pow((c+d*v)/(1+e*v),b));
            }
        }
    };
    bool read(AVFrame *frame) {
        auto side=av_frame_get_side_data(frame,AV_FRAME_DATA_DOVI_METADATA);
        if(!side||side->size<sizeof(AVDOVIMetadata))return false;
        auto color=av_dovi_get_color((const AVDOVIMetadata*)side->data);
        constexpr float m[9]={3.064397f,-2.165961f,.101557f,-.656131f,1.785569f,-.129440f,
                              .017361f,-.047245f,1.029889f};
        for(int i=0;i<3;i++) {
            offset[i]=float(av_q2d(color->ycc_to_rgb_offset[i]));
            if(!std::isfinite(offset[i])||std::abs(offset[i])>1)return false;
            for(int j=0;j<3;j++) {
                int n=3*i+j;
                input[n]=float(av_q2d(color->ycc_to_rgb_matrix[n]));
                for(int k=0;k<3;k++)linear[n]+=m[3*i+k]*float(av_q2d(color->rgb_to_lms_matrix[3*k+j]));
                if(!std::isfinite(input[n])||!std::isfinite(linear[n])||
                   std::abs(input[n])>16||std::abs(linear[n])>16)return false;
            }
        }
        return true;
    }
    static float dot(float const *row,float const *p) {return row[0]*p[0]+row[1]*p[1]+row[2]*p[2];}
    static uint16_t pack(float code) {return uint16_t(int(std::clamp(code+.5f,0.f,1023.f))<<6);}
    void write(AVFrame *frame,uint16_t *out,bool enhanced) const {
        static const Transfer lut;
        int w=frame->width,h=frame->height;
        auto chroma=out+w*h;
        for(int y=0;y<h;y+=2) {
            const uint16_t *l[2]={plz_row(frame,0,y),plz_row(frame,0,y+1)};
            auto u=plz_row(frame,1,y/2),v=plz_row(frame,2,y/2);
            for(int x=0;x<w;x+=2) {
                unsigned uv=y/2*w+x;
                float cb=0,cr=0;
                for(int j=0;j<2;j++)for(int k=0;k<2;k++) {
                    unsigned pos=(y+j)*w+x+k;
                    if(!enhanced){out[pos]=uint16_t(l[j][x+k]<<6);continue;}
                    float src[]={l[j][x+k]/1024.f-offset[0],u[x/2]/1024.f-offset[1],v[x/2]/1024.f-offset[2]};
                    float light[3],rgb[3];
                    for(int i=0;i<3;i++)light[i]=lut.decode[int(4096*std::clamp(dot(input+3*i,src),0.f,1.f)+.5f)];
                    for(int i=0;i<3;i++)rgb[i]=lut.encode[int(65536*std::sqrt(std::clamp(dot(linear+3*i,light),0.f,1.f))+.5f)];
                    float luma=.2627f*rgb[0]+.6780f*rgb[1]+.0593f*rgb[2];
                    out[pos]=pack(64+876*luma);
                    cb+=(rgb[2]-luma)/1.8814f;cr+=(rgb[0]-luma)/1.4746f;
                }
                chroma[uv]=enhanced?pack(512+224*cb):uint16_t(u[x/2]<<6);
                chroma[uv+1]=enhanced?pack(512+224*cr):uint16_t(v[x/2]<<6);
            }
        }
    }
};
