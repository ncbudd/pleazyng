// SPDX-License-Identifier: GPL-3.0-or-later
// Render the production compositor into a Mesa pbuffer. Only VI2 is simulated.
#include <EGL/egl.h>
#include <GLES3/gl3.h>
#include <assert.h>
#include <stdlib.h>
#include "hdr.h"
#include "hdr_output.h"
#include "hdr_policy.h"
#include "native_hdr.h"

static bool ready;
static int composites, failures;
void plzHdrComposited(unsigned panes) { assert(panes == 4); ++composites; }
void plzHdrSetRenderReady(bool value) { ready = value; }
void plzHdrPoll(int w, int h) { assert(w == 16 && h == 16); }
bool plzHdrActive(void) { return ready; }
void plzHdrRenderFailed(void) { ++failures; ready = false; }
float plzHdrWhite(void) { return PLZ_HDR_SDR_WHITE; }
float plzHdrPeak(void) { return 1000; }

static GLuint plane(GLenum format, GLenum channels, const void *bytes) {
    GLuint tex;
    glGenTextures(1, &tex);
    glBindTexture(GL_TEXTURE_2D, tex);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexImage2D(GL_TEXTURE_2D, 0, format, 1, 1, 0, channels, GL_UNSIGNED_BYTE, bytes);
    return tex;
}

static void check(int x, int y, int expected) {
    uint32_t pixel;
    glReadPixels(x, y, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, &pixel);
    assert(glGetError() == GL_NO_ERROR);
    assert((pixel >> 30) == 3);
    for (int shift = 0; shift < 30; shift += 10)
        assert(abs((int)((pixel >> shift) & 1023) - expected) <= 1);
}

int main(void) {
    EGLDisplay d = eglGetDisplay(EGL_DEFAULT_DISPLAY);
    assert(eglInitialize(d, NULL, NULL));
    const EGLint attr[] = {EGL_SURFACE_TYPE, EGL_PBUFFER_BIT, EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT,
                           EGL_RED_SIZE, 8, EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_ALPHA_SIZE, 8, EGL_NONE};
    EGLConfig cfg;
    EGLint n;
    assert(eglChooseConfig(d, attr, &cfg, 1, &n) && n);
    const EGLint size[] = {EGL_WIDTH, 16, EGL_HEIGHT, 16, EGL_NONE};
    const EGLint version[] = {EGL_CONTEXT_CLIENT_VERSION, 3, EGL_NONE};
    EGLSurface s = eglCreatePbufferSurface(d, cfg, size);
    EGLContext c = eglCreateContext(d, cfg, EGL_NO_CONTEXT, version);
    assert(eglMakeCurrent(d, s, s, c));
    plzHdrRenderSetup();
    assert(ready);
    GLuint textures[8];
    for (int i = 0; i < 4; i++) {
        // P010 limited-range neutral grey at four different PQ levels.
        uint16_t y = (64 + 146 * i) << 6, uv[] = {512 << 6, 512 << 6};
        textures[2*i] = plane(GL_RG8, GL_RG, &y);
        textures[2*i+1] = plane(GL_RGBA8, GL_RGBA, uv);
    }
    for (int pass = 0; pass < 2; pass++) {
        assert(plzHdrRenderBegin(16, 16));
        GfxVideoFrame frame = {.hdr_output = HDR_PQ, .plz.wide = true};
        for (int i = 0; i < 4; i++) {
            int j = (i + pass) % 4;
            plzHdrRenderPane(textures[2*j], textures[2*j+1], &frame, (i%2)*960, (i/2)*540, 960, 540);
        }
        glEnable(GL_SCISSOR_TEST);
        glScissor(0, 0, 2, 2);
        glClearColor(1, 1, 1, 1);
        glClear(GL_COLOR_BUFFER_BIT);
        glDisable(GL_SCISSOR_TEST);
        plzHdrRenderEnd();
        assert(composites == pass + 1);
        assert(glIsEnabled(GL_DITHER));
        assert(glGetError() == GL_NO_ERROR);
        for (int i = 0; i < 4; i++)
            check(4 + (i%2)*8, 12 - (i/2)*8, (int)lroundf(((i+pass)%4)*1023.f/6));
        check(0, 0, (int)lroundf(plz_hdr_nits_to_pq(plzHdrWhite()) * 1023));
    }
    // Same bright PQ input on both panes. The first clips at its source
    // peak, the second compresses a 4000-nit source to the display peak.
    uint16_t white = 940 << 6;
    GLuint highlight = plane(GL_RG8, GL_RG, &white);
    uint16_t shoulder = 765 << 6;
    GLuint mid = plane(GL_RG8, GL_RG, &shoulder);
    assert(plzHdrRenderBegin(16, 16));
    GfxVideoFrame bright = {.hdr_output = HDR_PQ, .plz.wide = true, .hdr_output_peak = 500};
    plzHdrRenderPane(highlight, textures[1], &bright, 0, 0, 960, 540);
    bright.hdr_output_peak = 4000;
    plzHdrRenderPane(highlight, textures[1], &bright, 960, 0, 960, 540);
    plzHdrRenderPane(mid, textures[1], &bright, 0, 540, 960, 540);
    bright.hdr_output = HDR_HLG;
    bright.hdr_output_peak = 1000;
    plzHdrRenderPane(highlight, textures[1], &bright, 960, 540, 960, 540);
    plzHdrRenderEnd();
    assert(composites == 3);
    check(4, 12, (int)lroundf(plz_hdr_nits_to_pq(500) * 1023));
    check(12, 12, (int)lroundf(plz_hdr_nits_to_pq(plzHdrPeak()) * 1023));
    // Double-precision BT.2390 spline at (765 - 64) / 876 for 4000 -> 1000
    // nits gives 761.97 in full-range 10-bit PQ. HLG white is 1000 nits.
    check(4, 4, 762);
    check(12, 4, (int)lroundf(plz_hdr_nits_to_pq(1000) * 1023));
    glDeleteTextures(1, &mid);
    glDeleteTextures(1, &highlight);
    assert(plzHdrRenderBegin(16, 16));
    plzHdrRenderEnd();
    assert(composites == 3);
    check(8, 8, 0);
    assert(failures == 0);

    // A texture created for another target cannot be bound as a Y plane.
    // Even if the swap succeeds, this draw must never advance the HDR trial.
    GLuint incompatible;
    glGenTextures(1, &incompatible);
    glBindTexture(GL_TEXTURE_CUBE_MAP, incompatible);
    assert(plzHdrRenderBegin(16, 16));
    assert(glGetError() == GL_NO_ERROR);
    plzHdrRenderPane(incompatible, textures[1], &bright, 0, 0, 1920, 1080);
    plzHdrRenderEnd();
    assert(failures == 1 && composites == 3);
    assert(!plzHdrRenderBegin(16, 16));
    assert(glGetError() == GL_NO_ERROR);
    glDeleteTextures(1, &incompatible);

    // A missing UV plane does not itself cause a GLES error.
    plzHdrRenderTeardown();
    plzHdrRenderSetup();
    assert(plzHdrRenderBegin(16, 16));
    plzHdrRenderPane(textures[0], 0, &bright, 0, 0, 1920, 1080);
    plzHdrRenderEnd();
    assert(failures == 2 && composites == 3);
    GLint target = -1;
    glGetIntegerv(GL_FRAMEBUFFER_BINDING, &target);
    assert(target == 0 && glGetError() == GL_NO_ERROR);
    glDeleteTextures(8, textures);
    plzHdrRenderTeardown();
    eglMakeCurrent(d, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    eglDestroyContext(d, c);
    eglDestroySurface(d, s);
    eglTerminate(d);
}
