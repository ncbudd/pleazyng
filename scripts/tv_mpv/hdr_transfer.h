// SPDX-License-Identifier: GPL-3.0-or-later
// BT.2100 limited-range, non-constant luminance 4:2:0. Callers have
// already selected a compatible base layer or decoded an ordinary HDR frame.
#pragma once
#include "dv_workers.h"
#include <math.h>
#include <pthread.h>
#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>
#include <stdlib.h>

struct pz_planes {
    const uint8_t *data[3];
    ptrdiff_t stride[3];
    int w, h;
    bool p010;
};

struct pz_rgb { float r, g, b; };
#define PZ_STEPS 4096
static struct {
    float scene[PZ_STEPS+1], gain[PZ_STEPS+1], pq[PZ_STEPS+1], nits[PZ_STEPS+1];
    float pq_full[PZ_STEPS+1];
    uint8_t srgb[PZ_STEPS+1];
} pz_tables;
static pthread_once_t pz_initialized = PTHREAD_ONCE_INIT;
static void pz_init_transfer(void) {
    const double m1 = 2610./16384, m2 = 2523./32, c1 = 3424./4096, c2 = 2413./128, c3 = 2392./128;
    for (int i = 0; i <= PZ_STEPS; ++i) {
        const double x = (double)i / PZ_STEPS;
        pz_tables.scene[i] = x <= .5 ? x*x/3 : (exp((x-.55991073)/.17883277)+.28466892)/12;
        // Nominal 1000 nit HLG display, gamma 1.2. Index gain and PQ by
        // sqrt(linear light) for better shadow resolution.
        pz_tables.gain[i] = 1000 * pow(x, .4);
        const double a = pow(x*x*.1, m1), b = pow(x, 1/m2);
        pz_tables.pq[i] = pow((c1+c2*a)/(1+c3*a), m2);
        const double full = pow(x*x, m1);
        pz_tables.pq_full[i] = pow((c1+c2*full)/(1+c3*full),m2);
        pz_tables.nits[i] = 10000 * pow(fmax(b-c1, 0)/(c2-c3*b), 1/m1);
        pz_tables.srgb[i] = lround(255*(x <= .0031308 ? 12.92*x : 1.055*pow(x, 1./2.4)-.055));
    }
}
static inline int pz_index(float x) {
    return x <= 0 ? 0 : x >= 1 ? PZ_STEPS : (int)(x * PZ_STEPS + .5f);
}
static inline bool pz_valid_planes(const struct pz_planes *p) {
    if (!p || p->w <= 0 || p->w > 8192 || p->h <= 0 || p->h > 8192) return false;
    if (p->p010 && ((p->w | p->h) & 1)) return false;
    for (int i = 0; i < (p->p010 ? 2 : 3); ++i) {
        int bytes = i && !p->p010 ? ((p->w + 1)/2)*2 : p->w*2;
        if (!p->data[i] || ((uintptr_t)p->data[i] & 1) || (p->stride[i] & 1) ||
            (p->stride[i] > -bytes && p->stride[i] < bytes)) return false;
    }
    return true;
}
static inline float pz_sample(const struct pz_planes *p, int i, int x, int y) {
    if (p->p010) {
        int plane=!!i;
        const uint16_t *row=(const void *)(p->data[plane]+y*p->stride[plane]);
        return row[i ? 2*x+i-1 : x] >> 6;
    }
    return ((const uint16_t *)(p->data[i] + y*p->stride[i]))[x];
}
static inline float pz_y2020(struct pz_rgb v) {
    return .2627f*v.r + .6780f*v.g + .0593f*v.b;
}
static inline struct pz_rgb pz_linear(const struct pz_planes *p, int x, int y, bool hlg) {
    float l = (pz_sample(p, 0, x, y)-64)/876;
    float u = (pz_sample(p, 1, x/2, y/2)-512)/896;
    float v = (pz_sample(p, 2, x/2, y/2)-512)/896;
    const float *t = hlg ? pz_tables.scene : pz_tables.nits;
    struct pz_rgb rgb = {t[pz_index(l + 1.4746f*v)], t[pz_index(l - .164553f*u - .571353f*v)],
                         t[pz_index(l + 1.8814f*u)]};
    if (hlg) {
        float gain = pz_tables.gain[pz_index(sqrtf(pz_y2020(rgb)))];
        rgb.r *= gain; rgb.g *= gain; rgb.b *= gain;
    }
    return rgb;
}
static inline float pz_encode_pq(float light) {
    return pz_tables.pq[pz_index(sqrtf(light*.001f))];
}
// Reuse the scratch picture until the VO is destroyed. Never modify a
// decoder-owned frame (paused redraws and captures can reference it).
struct pz_pq_buffer { uint16_t *data; size_t capacity; };
struct pz_pq_job {
    const struct pz_planes *src;
    struct pz_pq_buffer *out;
    bool left,hlg;
};

static void pz_pq_rows(void *context,int band,int count) {
    const struct pz_pq_job *job=context;
    const struct pz_planes *p=job->src;
    struct pz_pq_buffer *out=job->out;
    const bool left=job->left;
    const size_t pixels=(size_t)p->w*p->h;
    int first=2*(p->h/2*band/count), end=2*(p->h/2*(band+1)/count);
    if (!job->hlg) {
        // The native plane takes planar, right-aligned PQ samples.
        for (int y=first;y<end;y++) {
            const uint16_t *row=(const void *)(p->data[0]+y*p->stride[0]);
            for (int x=0;x<p->w;x++) out->data[y*p->w+x]=row[x]>>6;
        }
        for (int y=first/2;y<end/2;y++) {
            const uint16_t *row=(const void *)(p->data[1]+y*p->stride[1]);
            size_t off = pixels + (size_t)y * (size_t)(p->w / 2);
            for (int x=0;x<p->w/2;x++) {
                out->data[off+x]=row[2*x]>>6;
                out->data[off+pixels/4+x]=row[2*x+1]>>6;
            }
        }
        return;
    }
    for (int y=first;y<end;y+=2) {
        for (int x = 0; x < p->w; x += 2) {
            float cb = 0, cr = 0;
            for (int j = 0; j < 4; ++j) {
                int sx = x + (j&1), sy = y + (j>>1);
                struct pz_rgb v = pz_linear(p, sx, sy, true);
                struct pz_rgb pq = {pz_encode_pq(v.r), pz_encode_pq(v.g), pz_encode_pq(v.b)};
                float l = pz_y2020(pq);
                out->data[sy*p->w + sx] = (uint16_t)(64.5f + 876*l);
                float weight = left ? ((j&1) ? 0 : .5f) : .25f;
                cb += weight*(pq.b-l)/1.8814f;
                cr += weight*(pq.r-l)/1.4746f;
            }
            size_t offset = pixels + (size_t)(y / 2) * (size_t)(p->w / 2) + (size_t)(x / 2);
            out->data[offset] = (uint16_t)(512.5f + 896*cb);
            out->data[offset + pixels/4] = (uint16_t)(512.5f + 896*cr);
        }
    }
}

static inline bool pz_planar_pq(const struct pz_planes *p,struct pz_pq_buffer *out,
                                bool left,bool hlg,struct pz_pool **pool) {
    if (!out || !pz_valid_planes(p) || ((p->w | p->h) & 1) || (!p->p010 && !hlg)) return false;
    const size_t pixels=(size_t)p->w*p->h;
    if (out->capacity < pixels) {
        uint16_t *next = realloc(out->data, pixels*3);
        if (!next) return false;
        out->data = next;
        out->capacity = pixels;
    }
    if (hlg) pthread_once(&pz_initialized,pz_init_transfer);
    struct pz_pq_job job={p,out,left,hlg};
    pz_run(p->h>=256?pool:NULL,pz_pq_rows,&job);
    return true;
}

static inline bool pz_hlg_to_pq(const struct pz_planes *p,struct pz_pq_buffer *out,bool left) {
    return pz_planar_pq(p,out,left,true,NULL);
}
// Map absolute display light into the sRGB texture before compositing UI.
// Extended Reinhard with a 1000-nit default white point and hue-preserving gain.
// Desaturate out-of-gamut Rec.709 values towards the same mapped luminance.
struct pz_sdr_job {
    const struct pz_planes *src;
    uint8_t *dst;
    ptrdiff_t stride;
    int width,height;
    bool hlg;
    float shoulder;
};

static void pz_sdr_rows(void *context,int band,int count) {
    const struct pz_sdr_job *job=context;
    const struct pz_planes *p=job->src;
    const int width=job->width,height=job->height;
    const float shoulder=job->shoulder;
    const bool hlg=job->hlg;
    const int end=height*(band+1)/count;
    for (int y=height*band/count;y<end;++y) {
        uint8_t *row = job->dst + job->stride*y;
        int sy = ((2*y+1)*p->h)/(2*height);
        for (int x = 0; x < width; ++x) {
            int sx = ((2*x+1)*p->w)/(2*width);
            struct pz_rgb v = pz_linear(p, sx, sy, hlg);
            float l = pz_y2020(v);
            float scale = (1 + l*shoulder)/(100 + l);
            float grey = fminf(l*scale, 1);
            float r = scale*(1.660491f*v.r - .587641f*v.g - .072850f*v.b) - grey;
            float g = scale*(-.124550f*v.r + 1.1329f*v.g - .008350f*v.b) - grey;
            float b = scale*(-.018151f*v.r - .100579f*v.g + 1.118730f*v.b) - grey;
            float low = fminf(r, fminf(g,b)), high = fmaxf(r, fmaxf(g,b));
            float sat = low < -grey ? -grey/low : 1;
            if (high > 1-grey) sat = fminf(sat, (1-grey)/high);
            row[4*x+0] = pz_tables.srgb[pz_index(grey + sat*r)];
            row[4*x+1] = pz_tables.srgb[pz_index(grey + sat*g)];
            row[4*x+2] = pz_tables.srgb[pz_index(grey + sat*b)];
            row[4*x+3] = 255;
        }
    }
}

static inline bool pz_render_sdr(struct pz_pool **pool,const struct pz_planes *p, bool hlg, float peak, uint8_t *dst,
                                 ptrdiff_t stride, int width, int height) {
    if (!pz_valid_planes(p) || !dst || width < 1 || height < 1 || width > 8192 || height > 8192 ||
        (stride > -4*width && stride < 4*width)) return false;
    pthread_once(&pz_initialized, pz_init_transfer);
    // Retain the default for HLG, absent metadata or dim scenes. Roll off
    // brighter PQ highlights to the measured scene peak instead of clipping.
    float white = !hlg && isfinite(peak) && peak > 1000 && peak <= 10000 ? peak : 1000;
    struct pz_sdr_job job={p,dst,stride,width,height,hlg,100 / (white * white)};
    pz_run(height>=256?pool:NULL,pz_sdr_rows,&job);
    return true;
}
static inline bool pz_map_hdr_to_sdr(const struct pz_planes *p, bool hlg, float peak, uint8_t *dst,
                                     ptrdiff_t stride, int width, int height) {
    return pz_render_sdr(NULL,p,hlg,peak,dst,stride,width,height);
}

static inline bool pz_hdr_to_sdr(const struct pz_planes *p, bool hlg, uint8_t *dst,
                                 ptrdiff_t stride, int width, int height) {
    return pz_map_hdr_to_sdr(p,hlg,0,dst,stride,width,height);
}
