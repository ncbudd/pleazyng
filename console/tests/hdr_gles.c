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
static int composites;
void plzHdrComposited(void) { ++composites; }
void plzHdrSetRenderReady(bool value) { ready = value; }
void plzHdrPoll(int w, int h) { assert(w == 16 && h == 16); }
bool plzHdrActive(void) { return ready; }
void plzHdrRenderFailed(void) { abort(); }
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
    assert(plzHdrRenderBegin(16, 16));
    plzHdrRenderEnd();
    assert(composites == 2);
    check(8, 8, 0);
    glDeleteTextures(8, textures);
    plzHdrRenderTeardown();
    eglMakeCurrent(d, EGL_NO_SURFACE, EGL_NO_SURFACE, EGL_NO_CONTEXT);
    eglDestroyContext(d, c);
    eglDestroySurface(d, s);
    eglTerminate(d);
}
