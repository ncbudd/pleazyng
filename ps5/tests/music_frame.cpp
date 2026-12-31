// SPDX-License-Identifier: GPL-3.0-or-later
// Host rasterization of the production music draw list using the Flutter
// fixture in test/ng/b11/player_test.dart. No window or console is needed.
#include "draw_fixture.hpp"
#include "gfx/gl_batch.hpp"
#include "gfx/gl_program.hpp"
#include <EGL/egl.h>
#include <cstdarg>
#include <cstdio>
namespace hui::sys {
std::int64_t monotonic_us(){
    return std::chrono::duration_cast<std::chrono::microseconds>(
        std::chrono::steady_clock::now().time_since_epoch()).count();
}
void log(const char* format,...){
    va_list args;va_start(args,format);std::vfprintf(stderr,format,args);va_end(args);
    std::fputc('\n',stderr);
}
}
int main(int argc,char** argv){
    assert(argc==3 || argc==4);
    constexpr int w=2400,h=1350;
    auto display=eglGetDisplay(EGL_DEFAULT_DISPLAY);
    assert(eglInitialize(display,nullptr,nullptr) && eglBindAPI(EGL_OPENGL_API));
    EGLint configAttrs[]={EGL_SURFACE_TYPE,EGL_PBUFFER_BIT,EGL_RENDERABLE_TYPE,EGL_OPENGL_BIT,
        EGL_RED_SIZE,8,EGL_GREEN_SIZE,8,EGL_BLUE_SIZE,8,EGL_NONE};
    EGLConfig config;EGLint count;
    assert(eglChooseConfig(display,configAttrs,&config,1,&count) && count);
    EGLint attrs[]={EGL_WIDTH,w,EGL_HEIGHT,h,EGL_NONE};
    auto surface=eglCreatePbufferSurface(display,config,attrs);
    auto gl=eglCreateContext(display,config,EGL_NO_CONTEXT,nullptr);
    assert(surface && gl && eglMakeCurrent(display,surface,surface,gl));
    using namespace hui::gfx;
    set_glsl_prefix("#version 450 core\n");
    GlBatch batch;
    assert(batch.init());
    Font normal,bold;
    load(normal,argv[1]);load(bold,argv[2]);
    overlay::Context ctx{};
    ctx.fonts.regular={&normal,batch.create_font_texture(normal)};
    ctx.fonts.semibold={&bold,batch.create_font_texture(bold)};
    ctx.fonts.display=ctx.fonts.semibold;
    std::vector<uint32_t> pixels(200*300);
    assert(fread(pixels.data(),4,pixels.size(),stdin)==pixels.size());
    auto& m=plztv::musicPanel;
    m.sample(pixels.data(),200,300,1);
    auto cover=batch.create_texture(200,300,reinterpret_cast<uint8_t*>(pixels.data()));
    auto bg=batch.create_texture(m.backdropWidth,m.backdropHeight,reinterpret_cast<uint8_t*>(m.backdrop.data()));
    m.active=true;m.clock="8:41 PM";m.title="Be at Peace with Yourself";
    m.artist="Example Artist";m.album="Life Is People  ·  2012";
    m.signal="FLAC 44.1 kHz · 16 bit  ·  Living room";
    m.source="Sunday morning";m.total=9;m.index=3;m.first=4;m.seconds=74;m.duration=178;
    m.rows={"Vertigo","I Saw the Light","Honey, Honey","Astral Levitation"};
    m.details.fill("Example Artist  ·  Life Is People");m.lengths={311,207,284,189};
    if(argc==4){
        std::ifstream input(argv[3]);
        std::string lrc((std::istreambuf_iterator<char>(input)),{});
        auto& lyrics=plztv::playbackTools.lyrics;
        lyrics=std::make_shared<plztv::Lyrics>();lyrics->parseText(lrc);
        lyrics->update(m.seconds);assert(lyrics->active==3);
        m.focus=plztv::MusicPanel::Lines;
    }
    DrawList list;
    overlay::plz_music_draw(list,ctx,cover,200,300,m.title,bg);
    batch.draw(list,fit_viewport(w,h),w,h);
    pixels.resize(w*h);
    glReadPixels(0,0,w,h,GL_RGBA,GL_UNSIGNED_BYTE,pixels.data());
    assert(glGetError()==GL_NO_ERROR);
    for(int y=h-1;y>=0;--y)assert(fwrite(pixels.data()+y*w,4,w,stdout)==w);
    batch.release();
    eglMakeCurrent(display,EGL_NO_SURFACE,EGL_NO_SURFACE,EGL_NO_CONTEXT);
    eglDestroyContext(display,gl);eglDestroySurface(display,surface);eglTerminate(display);
}
