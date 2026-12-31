// SPDX-License-Identifier: GPL-3.0-or-later
// Native Switch 2 HDR compositor. The GPU backend draws shapes and glyphs into
// an offscreen RGBA8 target in display gamma space. This module overlays up to
// four HDR video panes (converted in linear BT.2020 light), adds SDR UI at the
// display's paper white, tone maps to the display peak, and packs PQ into
// RGB10A2 for the GSV RGB10A2_PQ swapchain.
#include <GLES3/gl3.h>
#include <math.h>
#include <string.h>

#include "gfx.h"
#include "hdr.h"
#include "hdr_output.h"
#include "hdr_policy.h"
#include "native_hdr.h"

#define HDR_PANES 4
#define HDR_UNIT_UI 0
#define HDR_UNIT_Y0 2
#define HDR_UNIT_UV0 3
#define HDR_UNIT_Y1 4
#define HDR_UNIT_UV1 5
#define HDR_UNIT_Y2 6
#define HDR_UNIT_UV2 7
#define HDR_UNIT_Y3 8
#define HDR_UNIT_UV3 9

static const char *const HDR_VERTEX_SHADER =
    "#version 300 es\n"
    "precision highp float;\n"
    "layout(location = 0) in vec2 position;\n"
    "void main() {\n"
    "    gl_Position = vec4(position, 0.0, 1.0);\n"
    "}\n";

static const char *const HDR_FRAGMENT_HEAD =
    "#version 300 es\n"
    "precision highp float;\n"
    "precision highp sampler2D;\n"
    "uniform sampler2D ui_tex;\n"
    "uniform sampler2D y0, uv_tex0, y1, uv_tex1, y2, uv_tex2, y3, uv_tex3;\n"
    "uniform vec2 resolution;\n"
    "uniform float paper_white;\n"
    "uniform vec4 pane_rect[4];\n"
    "uniform int pane_active[4], pane_meta[4];\n"
    "uniform vec3 pane_offset[4], pane_scale[4];\n"
    "uniform vec4 pane_curve[4];\n"
    "uniform mat3 pane_opponent[4], pane_linear[4];\n"
    "out vec4 color;\n"
    "const float M1 = 0.1593017578125, M2 = 78.84375, C1 = 0.8359375, C2 = 18.8515625, C3 = 18.6875;\n"
    "const mat3 YUV_2020 = mat3(1.0, 1.0, 1.0, 0.0, -0.16455, 1.8814, 1.4746, -0.57135, 0.0);\n"
    "const mat3 BT709_2020 = mat3(0.6274, 0.0691, 0.0164, 0.3293, 0.9195, 0.0880, 0.0433, 0.0113, 0.8956);\n"
    "const vec3 LUMA_2020 = vec3(0.2627, 0.6780, 0.0593);\n"
    "vec3 pqToNits(vec3 e) {\n"
    "    vec3 p = pow(clamp(e, 0.0, 1.0), vec3(1.0 / M2));\n"
    "    return 10000.0 * pow(max(p - C1, 0.0) / (C2 - C3 * p), vec3(1.0 / M1));\n"
    "}\n"
    "vec3 nitsToPq(vec3 n) {\n"
    "    vec3 l = pow(clamp(n / 10000.0, 0.0, 1.0), vec3(M1));\n"
    "    return pow((C1 + C2 * l) / (1.0 + C3 * l), vec3(M2));\n"
    "}\n"
    "vec3 hlgToNits(vec3 e) {\n"
    "    e = clamp(e, 0.0, 1.0);\n"
    "    vec3 scene = mix((exp((e - 0.55991073) / 0.17883277) + 0.28466892) / 12.0, e * e / 3.0,\n"
    "                     vec3(lessThanEqual(e, vec3(0.5))));\n"
    "    return 1000.0 * pow(max(dot(scene, LUMA_2020), 1e-6), 0.2) * scene;\n"
    "}\n"
    "vec3 paneLinear(vec2 ys, vec4 cs, int meta, vec3 off, vec3 sc, vec4 cv, mat3 opponent, mat3 linearRGB) {\n"
    "    const vec2 unpack10 = vec2(1.0 / 256.0, 1.0);\n"
    "    bool enhanced = (meta & 2) != 0;\n"
    "    vec3 codes = ((meta & 4) != 0) ? vec3(dot(ys, unpack10), dot(cs.rg, unpack10), dot(cs.ba, unpack10))\n"
    "                                   : vec3(ys.r, cs.rg);\n"
    "    vec3 yuv = (codes - off) * sc;\n"
    "    vec3 rgb = clamp(enhanced ? opponent * yuv : YUV_2020 * yuv, 0.0, 1.0);\n"
    "    vec3 nits = ((meta & 1) != 0) ? hlgToNits(rgb) : pqToNits(rgb);\n"
    "    vec3 lin = max(enhanced ? linearRGB * nits : nits, 0.0);\n"
    "    float peak = max(lin.r, max(lin.g, lin.b));\n"
    "    if (peak <= cv.w) return lin;\n"
    "    float e = min(nitsToPq(vec3(peak)).x / cv.x, 1.0);\n"
    "    if (e > cv.z && cv.z < 1.0) {\n"
    "        float t = (e - cv.z) / (1.0 - cv.z), t2 = t * t, t3 = t2 * t;\n"
    "        e = (2.0 * t3 - 3.0 * t2 + 1.0) * cv.z + (t3 - 2.0 * t2 + t) * (1.0 - cv.z) +\n"
    "            (-2.0 * t3 + 3.0 * t2) * cv.y;\n"
    "    }\n"
    "    float target = pqToNits(vec3(e * cv.x)).x;\n"
    "    return lin * (peak > 0.0 ? target / peak : 0.0);\n"
    "}\n";

static const char *const HDR_FRAGMENT_TAIL =
    "void main() {\n"
    "    vec2 pos = vec2(gl_FragCoord.x / resolution.x, 1.0 - gl_FragCoord.y / resolution.y);\n"
    "    vec3 video = vec3(0.0);\n"
    "    if (pane_active[0] == 1 && pos.x >= pane_rect[0].x && pos.y >= pane_rect[0].y &&\n"
    "        pos.x <= pane_rect[0].z && pos.y <= pane_rect[0].w) {\n"
    "        vec2 uv = (pos - pane_rect[0].xy) / (pane_rect[0].zw - pane_rect[0].xy);\n"
    "        video = paneLinear(texture(y0, uv).rg, texture(uv_tex0, uv), pane_meta[0], pane_offset[0],\n"
    "                           pane_scale[0], pane_curve[0], pane_opponent[0], pane_linear[0]);\n"
    "    } else if (pane_active[1] == 1 && pos.x >= pane_rect[1].x && pos.y >= pane_rect[1].y &&\n"
    "               pos.x <= pane_rect[1].z && pos.y <= pane_rect[1].w) {\n"
    "        vec2 uv = (pos - pane_rect[1].xy) / (pane_rect[1].zw - pane_rect[1].xy);\n"
    "        video = paneLinear(texture(y1, uv).rg, texture(uv_tex1, uv), pane_meta[1], pane_offset[1],\n"
    "                           pane_scale[1], pane_curve[1], pane_opponent[1], pane_linear[1]);\n"
    "    } else if (pane_active[2] == 1 && pos.x >= pane_rect[2].x && pos.y >= pane_rect[2].y &&\n"
    "               pos.x <= pane_rect[2].z && pos.y <= pane_rect[2].w) {\n"
    "        vec2 uv = (pos - pane_rect[2].xy) / (pane_rect[2].zw - pane_rect[2].xy);\n"
    "        video = paneLinear(texture(y2, uv).rg, texture(uv_tex2, uv), pane_meta[2], pane_offset[2],\n"
    "                           pane_scale[2], pane_curve[2], pane_opponent[2], pane_linear[2]);\n"
    "    } else if (pane_active[3] == 1 && pos.x >= pane_rect[3].x && pos.y >= pane_rect[3].y &&\n"
    "               pos.x <= pane_rect[3].z && pos.y <= pane_rect[3].w) {\n"
    "        vec2 uv = (pos - pane_rect[3].xy) / (pane_rect[3].zw - pane_rect[3].xy);\n"
    "        video = paneLinear(texture(y3, uv).rg, texture(uv_tex3, uv), pane_meta[3], pane_offset[3],\n"
    "                           pane_scale[3], pane_curve[3], pane_opponent[3], pane_linear[3]);\n"
    "    }\n"
    "    vec4 u = texture(ui_tex, gl_FragCoord.xy / resolution);\n"
    "    float a = clamp(u.a, 0.0, 1.0);\n"
    "    vec3 ui = vec3(0.0);\n"
    "    if (a > 0.0001) {\n"
    "        vec3 straight = clamp(u.rgb / a, 0.0, 1.0);\n"
    "        ui = BT709_2020 * pow(straight, vec3(2.2)) * (paper_white * a);\n"
    "    }\n"
    "    vec3 lin = max(video * (1.0 - a) + ui, 0.0);\n"
    "    vec3 pq = nitsToPq(lin);\n"
    "    vec3 t = floor(clamp(pq, 0.0, 1.0) * 1023.0 + 0.5);\n"
    "    vec3 octets = vec3(mod(t.r, 256.0), floor(t.r / 256.0) + 4.0 * mod(t.g, 64.0),\n"
    "                       floor(t.g / 64.0) + 16.0 * mod(t.b, 16.0));\n"
    "    float alpha = floor(t.b / 16.0) + 192.0;\n"
    "    color = vec4(octets, alpha) / 255.0;\n"
    "}\n";

typedef struct {
    unsigned int tex[2];
    float rect[4];
    float opponent[9], linear[9], offset[3], scale[3], curve[4];
    int meta;
} HdrPane;

static HdrPane g_panes[HDR_PANES];
static int g_pane_count;
static GLuint g_program, g_vao, g_vbo, g_fbo, g_tex;
static GLint g_u_resolution, g_u_paper_white, g_u_rect, g_u_active, g_u_meta;
static GLint g_u_offset, g_u_scale, g_u_curve, g_u_opponent, g_u_linear;
static int g_fbo_w, g_fbo_h, g_width = GFX_FB_WIDTH, g_height = GFX_FB_HEIGHT;
static bool g_ready;

static GLuint compileShaderParts(GLenum type, const char *const *parts, int count) {
    GLuint shader = glCreateShader(type);
    glShaderSource(shader, count, parts, NULL);
    glCompileShader(shader);
    GLint ok = 0;
    glGetShaderiv(shader, GL_COMPILE_STATUS, &ok);
    if (!ok) {
        glDeleteShader(shader);
        return 0;
    }
    return shader;
}

static const float IDENTITY3[9] = {1, 0, 0, 0, 1, 0, 0, 0, 1};

void plzHdrRenderSetup(void) {
    // The high six blue bits are stored in the EGL alpha byte.
    GLint alpha = 0;
    glGetIntegerv(GL_ALPHA_BITS, &alpha);
    if (alpha != 8) {
        plzHdrSetRenderReady(false);
        return;
    }
    const char *const vertex_parts[1] = {HDR_VERTEX_SHADER};
    const char *const fragment_parts[2] = {HDR_FRAGMENT_HEAD, HDR_FRAGMENT_TAIL};
    GLuint vs = compileShaderParts(GL_VERTEX_SHADER, vertex_parts, 1);
    GLuint fs = compileShaderParts(GL_FRAGMENT_SHADER, fragment_parts, 2);
    if (!vs || !fs) {
        if (vs)
            glDeleteShader(vs);
        if (fs)
            glDeleteShader(fs);
        g_ready = false;
        plzHdrSetRenderReady(false);
        return;
    }
    g_program = glCreateProgram();
    glAttachShader(g_program, vs);
    glAttachShader(g_program, fs);
    glLinkProgram(g_program);
    glDeleteShader(vs);
    glDeleteShader(fs);
    GLint linked = 0;
    glGetProgramiv(g_program, GL_LINK_STATUS, &linked);
    if (!linked) {
        glDeleteProgram(g_program);
        g_program = 0;
        g_ready = false;
        plzHdrSetRenderReady(false);
        return;
    }
    glUseProgram(g_program);
    glUniform1i(glGetUniformLocation(g_program, "ui_tex"), HDR_UNIT_UI);
    glUniform1i(glGetUniformLocation(g_program, "y0"), HDR_UNIT_Y0);
    glUniform1i(glGetUniformLocation(g_program, "uv_tex0"), HDR_UNIT_UV0);
    glUniform1i(glGetUniformLocation(g_program, "y1"), HDR_UNIT_Y1);
    glUniform1i(glGetUniformLocation(g_program, "uv_tex1"), HDR_UNIT_UV1);
    glUniform1i(glGetUniformLocation(g_program, "y2"), HDR_UNIT_Y2);
    glUniform1i(glGetUniformLocation(g_program, "uv_tex2"), HDR_UNIT_UV2);
    glUniform1i(glGetUniformLocation(g_program, "y3"), HDR_UNIT_Y3);
    glUniform1i(glGetUniformLocation(g_program, "uv_tex3"), HDR_UNIT_UV3);
    g_u_resolution = glGetUniformLocation(g_program, "resolution");
    g_u_paper_white = glGetUniformLocation(g_program, "paper_white");
    g_u_rect = glGetUniformLocation(g_program, "pane_rect[0]");
    g_u_active = glGetUniformLocation(g_program, "pane_active[0]");
    g_u_meta = glGetUniformLocation(g_program, "pane_meta[0]");
    g_u_offset = glGetUniformLocation(g_program, "pane_offset[0]");
    g_u_scale = glGetUniformLocation(g_program, "pane_scale[0]");
    g_u_curve = glGetUniformLocation(g_program, "pane_curve[0]");
    g_u_opponent = glGetUniformLocation(g_program, "pane_opponent[0]");
    g_u_linear = glGetUniformLocation(g_program, "pane_linear[0]");

    glGenVertexArrays(1, &g_vao);
    glBindVertexArray(g_vao);
    glGenBuffers(1, &g_vbo);
    glBindBuffer(GL_ARRAY_BUFFER, g_vbo);
    static const float triangle[6] = {-1.0f, -1.0f, 3.0f, -1.0f, -1.0f, 3.0f};
    glBufferData(GL_ARRAY_BUFFER, sizeof(triangle), triangle, GL_STATIC_DRAW);
    glVertexAttribPointer(0, 2, GL_FLOAT, GL_FALSE, 2 * sizeof(float), (void *)0);
    glEnableVertexAttribArray(0);
    g_ready = true;
    plzHdrSetRenderReady(true);
}

void plzHdrRenderTeardown(void) {
    if (g_fbo)
        glDeleteFramebuffers(1, &g_fbo);
    if (g_tex)
        glDeleteTextures(1, &g_tex);
    if (g_vbo)
        glDeleteBuffers(1, &g_vbo);
    if (g_vao)
        glDeleteVertexArrays(1, &g_vao);
    if (g_program)
        glDeleteProgram(g_program);
    g_fbo = g_tex = g_vbo = g_vao = g_program = 0;
    g_fbo_w = g_fbo_h = 0;
    g_pane_count = 0;
    g_ready = false;
    plzHdrSetRenderReady(false);
}

static bool ensureTarget(int width, int height) {
    if (g_fbo && g_fbo_w == width && g_fbo_h == height)
        return true;
    if (g_fbo)
        glDeleteFramebuffers(1, &g_fbo);
    if (g_tex)
        glDeleteTextures(1, &g_tex);
    g_fbo = g_tex = 0;
    glGenTextures(1, &g_tex);
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, g_tex);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_CLAMP_TO_EDGE);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_CLAMP_TO_EDGE);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, width, height, 0, GL_RGBA, GL_UNSIGNED_BYTE, NULL);
    glGenFramebuffers(1, &g_fbo);
    glBindFramebuffer(GL_FRAMEBUFFER, g_fbo);
    glFramebufferTexture2D(GL_FRAMEBUFFER, GL_COLOR_ATTACHMENT0, GL_TEXTURE_2D, g_tex, 0);
    if (glCheckFramebufferStatus(GL_FRAMEBUFFER) != GL_FRAMEBUFFER_COMPLETE) {
        glBindFramebuffer(GL_FRAMEBUFFER, 0);
        glDeleteFramebuffers(1, &g_fbo);
        glDeleteTextures(1, &g_tex);
        g_fbo = g_tex = 0;
        return false;
    }
    g_fbo_w = width;
    g_fbo_h = height;
    return true;
}

bool plzHdrRenderBegin(int width, int height) {
    g_width = width;
    g_height = height;
    g_pane_count = 0;
    plzHdrPoll(width, height);
    if (!g_ready || !plzHdrActive())
        return false;
    if (!ensureTarget(width, height)) {
        plzHdrRenderFailed();
        return false;
    }
    glBindFramebuffer(GL_FRAMEBUFFER, g_fbo);
    glViewport(0, 0, width, height);
    glClearColor(0.0f, 0.0f, 0.0f, 0.0f);
    glClear(GL_COLOR_BUFFER_BIT);
    return true;
}

void plzHdrRenderClear(void) {
    glClearColor(0.0f, 0.0f, 0.0f, 0.0f);
    glClear(GL_COLOR_BUFFER_BIT);
}

void plzHdrRenderPane(unsigned int tex_y, unsigned int tex_uv, const GfxVideoFrame *frame, float x, float y,
                      float w, float h) {
    if (!frame || g_pane_count >= HDR_PANES)
        return;
    HdrPane *p = &g_panes[g_pane_count++];
    memset(p, 0, sizeof(*p));
    p->tex[0] = tex_y;
    p->tex[1] = tex_uv;
    p->rect[0] = x / GFX_FB_WIDTH;
    p->rect[1] = y / GFX_FB_HEIGHT;
    p->rect[2] = (x + w) / GFX_FB_WIDTH;
    p->rect[3] = (y + h) / GFX_FB_HEIGHT;
    p->meta = (frame->hdr_output == HDR_HLG ? 1 : 0) | (frame->plz.used ? 2 : 0) | (frame->plz.wide ? 4 : 0);
    if (frame->plz.used) {
        memcpy(p->opponent, frame->plz.input, sizeof(p->opponent));
        memcpy(p->linear, frame->plz.linear, sizeof(p->linear));
        p->offset[0] = frame->plz.offset[0] * 256.0f / 255.0f;
        p->offset[1] = frame->plz.offset[1] * 256.0f / 255.0f;
        p->offset[2] = frame->plz.offset[2] * 256.0f / 255.0f;
        p->scale[0] = p->scale[1] = p->scale[2] = 255.0f / 256.0f;
    } else if (frame->full_range) {
        float scale = frame->plz.wide ? 1020.0f / 1023.0f : 1.0f;
        p->offset[0] = 0.0f;
        p->offset[1] = p->offset[2] = 128.0f / 255.0f;
        p->scale[0] = p->scale[1] = p->scale[2] = scale;
    } else {
        p->offset[0] = 16.0f / 255.0f;
        p->offset[1] = p->offset[2] = 128.0f / 255.0f;
        p->scale[0] = 255.0f / 219.0f;
        p->scale[1] = p->scale[2] = 255.0f / 224.0f;
    }
    float source_peak = frame->hdr_output_peak > 0.0f ? frame->hdr_output_peak : HDR_DEFAULT_PEAK_NITS;
    plz_hdr_tone_curve(source_peak, plzHdrPeak(), p->curve);
    // Below the spline knee, the peak maps to itself. Convert that boundary
    // to linear nits once per pane to skip two PQ conversions per pixel.
    p->curve[3] = plz_hdr_pq_to_nits(p->curve[0] * p->curve[2]);
}

void plzHdrRenderEnd(void) {
    if (!g_ready || !g_fbo || !plzHdrActive())
        return;

    float rect[HDR_PANES * 4] = {0};
    int active[HDR_PANES] = {0}, meta[HDR_PANES] = {0};
    float offset[HDR_PANES * 3] = {0}, scale[HDR_PANES * 3] = {0}, curve[HDR_PANES * 4] = {0};
    float opponent[HDR_PANES * 9], linear[HDR_PANES * 9];
    for (int i = 0; i < HDR_PANES * 9; i++)
        opponent[i] = linear[i] = IDENTITY3[i % 9];

    for (int i = 0; i < g_pane_count; i++) {
        HdrPane *p = &g_panes[i];
        // Texture zero is a legal bind but cannot supply a video plane.
        if (!p->tex[0] || !p->tex[1]) {
            glBindFramebuffer(GL_FRAMEBUFFER, 0);
            plzHdrRenderFailed();
            return;
        }
        active[i] = 1;
        meta[i] = p->meta;
        for (int j = 0; j < 4; j++)
            rect[i * 4 + j] = p->rect[j];
        for (int j = 0; j < 3; j++) {
            offset[i * 3 + j] = p->offset[j];
            scale[i * 3 + j] = p->scale[j];
        }
        memcpy(&curve[i * 4], p->curve, sizeof(p->curve));
        if (p->meta & 2) {
            memcpy(&opponent[i * 9], p->opponent, 9 * sizeof(float));
            memcpy(&linear[i * 9], p->linear, 9 * sizeof(float));
        }
    }

    glBindFramebuffer(GL_FRAMEBUFFER, 0);
    glViewport(0, 0, g_width, g_height);
    glDisable(GL_BLEND);
    // Dithering the carrier bytes corrupts the packed 10-bit channels.
    GLboolean dither = glIsEnabled(GL_DITHER);
    glDisable(GL_DITHER);
    glUseProgram(g_program);
    glActiveTexture(GL_TEXTURE0);
    glBindTexture(GL_TEXTURE_2D, g_tex);
    for (int i = 0; i < HDR_PANES; i++) {
        GLenum yunit = (GLenum)(HDR_UNIT_Y0 + i * 2), uvunit = (GLenum)(HDR_UNIT_UV0 + i * 2);
        glActiveTexture(GL_TEXTURE0 + yunit);
        glBindTexture(GL_TEXTURE_2D, i < g_pane_count ? g_panes[i].tex[0] : 0);
        glActiveTexture(GL_TEXTURE0 + uvunit);
        glBindTexture(GL_TEXTURE_2D, i < g_pane_count ? g_panes[i].tex[1] : 0);
    }
    glActiveTexture(GL_TEXTURE0);
    glUniform2f(g_u_resolution, (float)g_width, (float)g_height);
    glUniform1f(g_u_paper_white, plzHdrWhite());
    glUniform4fv(g_u_rect, HDR_PANES, rect);
    glUniform1iv(g_u_active, HDR_PANES, active);
    glUniform1iv(g_u_meta, HDR_PANES, meta);
    glUniform3fv(g_u_offset, HDR_PANES, offset);
    glUniform3fv(g_u_scale, HDR_PANES, scale);
    glUniform4fv(g_u_curve, HDR_PANES, curve);
    glUniformMatrix3fv(g_u_opponent, HDR_PANES, GL_FALSE, opponent);
    glUniformMatrix3fv(g_u_linear, HDR_PANES, GL_FALSE, linear);
    glBindVertexArray(g_vao);
    glDrawArrays(GL_TRIANGLES, 0, 3);
    if (dither)
        glEnable(GL_DITHER);
    glEnable(GL_BLEND);
    // EGL may still swap after a failed upload, bind or draw. A stale
    // picture must not advance the trial or qualify as an HDR frame.
    if (glGetError() != GL_NO_ERROR) {
        plzHdrRenderFailed();
        return;
    }
    if (g_pane_count)
        plzHdrComposited(g_pane_count);
}
