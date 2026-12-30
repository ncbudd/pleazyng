// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
// FFmpeg planar HEVC -> Media Foundation P010 or SDR NV12. Reconstructed values are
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
    static const Transfer& lookup() {
        static const Transfer lut;
        return lut;
    }
    // BT.2390 shoulder in PQ, 203-nit white and BT.1886 display gamma.
    // Linear values are relative to 10,000 nits. Use the full PQ range
    // when the mastering peak is unknown. Share the tables with D3D11.
    struct Sdr {
        float gain[65537],gamma[65537];
        Sdr() {
            constexpr double a=2610./16384,b=2523./32,c=3424./4096,d=2413./128,e=2392./128;
            constexpr double white=.0203;
            double v=std::pow(white,a);
            double target=std::pow((c+d*v)/(1+e*v),b),knee=1.5*target-.5;
            auto &pq=lookup();
            for(int i=0;i<=65536;++i) {
                double x=i/65536.,code=pq.encode[i];
                double n=x*x;
                if(code>knee) {
                    double t=(code-knee)/(1-knee);
                    double y=knee+(target-knee)*t*t*(3-2*t)+(1-knee)*t*(1-t)*(1-t);
                    double z=std::pow(y,1/b);
                    n=std::pow(std::max(z-c,0.)/(d-e*z),1/a);
                }
                gain[i]=float((i?std::min(n,white)/(x*x):1.)/white);
                gamma[i]=float(std::pow(x,2./2.4));
            }
        }
    };
    static const Sdr& sdrLookup() {
        static const Sdr lut;
        return lut;
    }
    bool read(AVFrame *frame) {
        auto md=plz_metadata(frame);
        if(!md)return false;
        auto color=av_dovi_get_color(md);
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
    static int index(float x) {
        return int(65536*std::sqrt(std::clamp(x,0.f,1.f))+.5f);
    }
    static void toSdr(const Sdr& lut,const float *bt2020,float *rgb) {
        constexpr float to709[9]={1.660491f,-.587641f,-.072850f,
                                  -.124550f,1.132900f,-.008350f,
                                  -.018151f,-.100579f,1.118730f};
        for(int i=0;i<3;++i)rgb[i]=std::clamp(dot(to709+3*i,bt2020),0.f,1.f);
        float gain=lut.gain[index(std::max({rgb[0],rgb[1],rgb[2]}))];
        for(int i=0;i<3;++i)rgb[i]=lut.gamma[index(rgb[i]*gain)];
    }
    void write(AVFrame *frame,void *dest,bool enhanced,bool sdr=false) const {
        auto const& lut=lookup();
        auto tone=sdr?&sdrLookup():nullptr;
        int w=frame->width,h=frame->height;
        auto out=static_cast<uint16_t*>(dest);
        auto nv=static_cast<uint8_t*>(dest);
        for(int y=0;y<h;y+=2) {
            const uint16_t *l[2]={plz_row(frame,0,y),plz_row(frame,0,y+1)};
            auto u=plz_row(frame,1,y/2),v=plz_row(frame,2,y/2);
            for(int x=0;x<w;x+=2) {
                unsigned uv=w*h+y/2*w+x;
                float cb=0,cr=0;
                for(int j=0;j<2;j++)for(int k=0;k<2;k++) {
                    unsigned pos=(y+j)*w+x+k;
                    if(!enhanced&&!sdr){out[pos]=uint16_t(l[j][x+k]<<6);continue;}
                    float light[3],rgb[3];
                    if(enhanced) {
                        float src[]={l[j][x+k]/1024.f-offset[0],u[x/2]/1024.f-offset[1],v[x/2]/1024.f-offset[2]};
                        float lms[3];
                        for(int i=0;i<3;i++)lms[i]=lut.decode[int(4096*std::clamp(dot(input+3*i,src),0.f,1.f)+.5f)];
                        for(int i=0;i<3;i++)light[i]=dot(linear+3*i,lms);
                    } else {
                        // Untouched limited-range PQ base, including a missing RPU.
                        float Y=(l[j][x+k]-64)/876.f,U=(u[x/2]-512)/896.f,V=(v[x/2]-512)/896.f;
                        float pq[]={Y+1.4746f*V,Y-.164553f*U-.571353f*V,Y+1.8814f*U};
                        for(int i=0;i<3;i++)light[i]=lut.decode[int(4096*std::clamp(pq[i],0.f,1.f)+.5f)];
                    }
                    if(sdr) {
                        toSdr(*tone,light,rgb);
                        float y709=.2126f*rgb[0]+.7152f*rgb[1]+.0722f*rgb[2];
                        nv[pos]=uint8_t(16.5f+219*y709);
                        cb+=(rgb[2]-y709)/1.8556f;cr+=(rgb[0]-y709)/1.5748f;
                    } else {
                        for(int i=0;i<3;i++)rgb[i]=lut.encode[index(light[i])];
                        float y2020=.2627f*rgb[0]+.6780f*rgb[1]+.0593f*rgb[2];
                        out[pos]=pack(64+876*y2020);
                        cb+=(rgb[2]-y2020)/1.8814f;cr+=(rgb[0]-y2020)/1.4746f;
                    }
                }
                if(sdr) {
                    nv[uv]=uint8_t(128.5f+56*cb);
                    nv[uv+1]=uint8_t(128.5f+56*cr);
                } else {
                    out[uv]=enhanced?pack(512+224*cb):uint16_t(u[x/2]<<6);
                    out[uv+1]=enhanced?pack(512+224*cr):uint16_t(v[x/2]<<6);
                }
            }
        }
    }
};
