"""Add native Switch 2 HDR output to the prepared KaiVideo player."""
from pathlib import Path
import shutil


def replace_once(path: Path, old: str, new: str) -> None:
    text = path.read_text()
    if text.count(old) != 1:
        raise ValueError(f"Review HDR integration point in {path.name}: {old!r}")
    path.write_text(text.replace(old, new))


def prepare_hdr(src: Path, edit, tree: Path) -> None:
    for name in ("hdr_policy.h", "native_hdr.h", "native_hdr.c", "hdr_output.h", "hdr_output.c"):
        shutil.copy(Path(__file__).resolve().parent / name, src)

    edit("gfx.h", "    float hdr_peak;   // Its brightest, in nits.\n} GfxVideoFrame;",
         "    float hdr_peak;   // Its brightest, in nits.\n"
         "    int hdr_output;   // Detected HDR kind for native output (hdr.h's HdrKind).\n"
         "    float hdr_output_peak;\n} GfxVideoFrame;")
    edit("gfx.h", "void gfxClear(Color color);",
         "void gfxClear(Color color);\n"
         "// Clears the video background: transparent over the HDR underlay, black in SDR.\n"
         "void gfxClearVideo(void);")

    edit("gfx.c", "void gfxClear(Color color)\n{\n    gfxFillRect(0, 0, GFX_WIDTH, GFX_HEIGHT, color);\n}",
         "void gfxClear(Color color)\n{\n    gfxFillRect(0, 0, GFX_WIDTH, GFX_HEIGHT, color);\n}\n\n"
         "void gfxClearVideo(void)\n{\n    gfxClear(GFX_RGB(0, 0, 0));\n}")

    edit("video.c", ".hdr = hdr, .hdr_peak = hdr_peak, .source = v->source, .plz = v->shown.plz,",
         ".hdr = hdr, .hdr_peak = hdr_peak, .source = v->source, .plz = v->shown.plz,\n"
         "            .hdr_output = (int)v->hdr, .hdr_output_peak = v->hdr_peak,")

    for name in ("main.c", "app_settings.c"):
        edit(name, '#include "extras.h"', '#include "extras.h"\n#include "native_hdr.h"')
    edit("main.c", "    appRootMakeFolder(g_folder);", "    appRootMakeFolder(g_folder);\n    plzHdrInit(g_folder);")
    edit("main.c", "    appSaveSettings(&app);\n    appIptvExit(&app);",
         "    appSaveSettings(&app);\n    plzHdrShutdown();\n    appIptvExit(&app);")
    edit("main.c", "    loadSettings(&app, folder, sizeof(folder));\n    plzSetMotion(app.config.neural);",
         "    loadSettings(&app, folder, sizeof(folder));\n    plzSetMotion(app.config.neural);\n"
         "    plzHdrSetEnabled(app.config.native_hdr);")
    edit("main.c", "    gfxClear(GFX_RGB(0, 0, 0));\n    plzMeasure(app->player", "    gfxClearVideo();\n    plzMeasure(app->player")
    edit("app_settings.c", "        plzSetMotion(app->config.neural);",
         "        plzSetMotion(app->config.neural);\n        plzHdrSetEnabled(app->config.native_hdr);")

    edit("settings.h", "    SETTING_COUNT,", "    SETTING_NATIVE_HDR,\n    SETTING_COUNT,")
    edit("settings.h", "    bool hdr_to_sdr;                      // HDR videos shown with SDR colors (tone mapped), not washed out.",
         "    bool hdr_to_sdr;                      // HDR videos shown with SDR colors (tone mapped), not washed out.\n"
         "    bool native_hdr;                      // Use the display's HDR output when it reports HDR.")
    edit("settings.c", 'N_("Audio and podcasts"),\n};',
         'N_("Audio and podcasts"), N_("Native HDR output"),\n};')
    edit("settings.c", "SETTING_CLOCK, SETTING_THEME, SETTING_COUNT}",
         "SETTING_CLOCK, SETTING_THEME, SETTING_NATIVE_HDR, SETTING_COUNT}")
    edit("settings.c", "c->hdr_to_sdr = true;", "c->hdr_to_sdr = true;\n    c->native_hdr = true;")
    edit("settings.c", '    else if (isKey(line, length, "hdr_to_sdr"))\n        c->hdr_to_sdr = strcmp(value, "0") != 0;',
         '    else if (isKey(line, length, "hdr_to_sdr"))\n        c->hdr_to_sdr = strcmp(value, "0") != 0;\n'
         '    else if (isKey(line, length, "native_hdr"))\n        c->native_hdr = strcmp(value, "0") != 0;')
    edit("settings.c", 'fprintf(f, "faster_4k=%d\\nhdr_to_sdr=%d\\n", c->faster_4k, c->hdr_to_sdr ? 1 : 0);',
         'fprintf(f, "faster_4k=%d\\nhdr_to_sdr=%d\\nnative_hdr=%d\\n", c->faster_4k, c->hdr_to_sdr ? 1 : 0,\n'
         '            c->native_hdr ? 1 : 0);')
    edit("settings.c", "row == SETTING_FASTER_4K || row == SETTING_HDR || row == SETTING_FEL || row == SETTING_NEURAL;",
         "row == SETTING_FASTER_4K || row == SETTING_HDR || row == SETTING_FEL || row == SETTING_NEURAL ||\n"
         "           row == SETTING_NATIVE_HDR;")
    edit("settings.c", "case SETTING_HDR: c->hdr_to_sdr = !c->hdr_to_sdr; break;",
         "case SETTING_NATIVE_HDR: c->native_hdr = !c->native_hdr; break;\n"
         "    case SETTING_HDR: c->hdr_to_sdr = !c->hdr_to_sdr; break;")
    edit("settings.c", 'case SETTING_HDR: snprintf(out, size, "%s", c->hdr_to_sdr ? T("On") : T("Off")); break;',
         'case SETTING_NATIVE_HDR: snprintf(out, size, "%s", c->native_hdr ? T("On") : T("Off")); break;\n'
         '    case SETTING_HDR: snprintf(out, size, "%s", c->hdr_to_sdr ? T("On") : T("Off")); break;')

    # With SDR mapping disabled or unavailable the same Main10 buffers
    # still feed the ordinary shader before HDR acquisition and on fallback.
    edit("gfx_gl.c", r'    "uniform mat3 to_rgb;', r'    "uniform int wide;\n" "uniform mat3 to_rgb;')
    edit("gfx_gl.c", "vec3(texture(plane_y, uv).r, texture(plane_uv, uv).rg)",
         "(wide == 1 ? vec3(texture(plane_y, uv).g, texture(plane_uv, uv).ga) : "
         "vec3(texture(plane_y, uv).r, texture(plane_uv, uv).rg))")
    edit("gfx_gl.c", '#include "hdr.h"\n',
         '#include "hdr.h"\n#ifdef __SWITCH2__\n#include "hdr_output.h"\n#include "native_hdr.h"\n#endif\n')
    edit("gfx_gl.c", "void gfxClear(Color color)\n{\n    solidFb(0, 0, GFX_FB_WIDTH, GFX_FB_HEIGHT, color, 255);\n}",
         "void gfxClear(Color color)\n{\n    solidFb(0, 0, GFX_FB_WIDTH, GFX_FB_HEIGHT, color, 255);\n}\n\n"
         "void gfxClearVideo(void)\n{\n#ifdef __SWITCH2__\n"
         "    if (plzHdrActive()) {\n        flush();\n        plzHdrRenderClear();\n        return;\n    }\n#endif\n"
         "    gfxClear(GFX_RGB(0, 0, 0));\n}")
    edit("gfx_gl.c", "    else\n        s->used = ++g_video_use;\n    glActiveTexture(GL_TEXTURE2);",
         "    else\n        s->used = ++g_video_use;\n#ifdef __SWITCH2__\n"
         "    if (frame->hdr_output != HDR_NONE) {\n        plzHdrNoteContent(true);\n"
         "        if (plzHdrActive()) {\n            plzHdrRenderPane(s->tex[0], s->tex[1], frame, x, y, w, h);\n"
         "            return;\n        }\n    }\n#endif\n    glActiveTexture(GL_TEXTURE2);")
    edit("gfx_gl.c", "    if (!videoSetup())\n        return false;\n    glUseProgram(g_program);",
         "    if (!videoSetup())\n        return false;\n#ifdef __SWITCH2__\n    plzHdrRenderSetup();\n#endif\n"
         "    glUseProgram(g_program);")
    edit("gfx_gl.c", "void gfxGlTeardown(void)\n{\n    videoTeardown();",
         "void gfxGlTeardown(void)\n{\n#ifdef __SWITCH2__\n    plzHdrRenderTeardown();\n#endif\n    videoTeardown();")
    edit("gfx_gl.c", "void gfxGlBeginFrame(int width, int height)\n{\n    glViewport(0, 0, width, height);\n"
                     "    glClearColor(0.0f, 0.0f, 0.0f, 1.0f);\n"
                     "    glClear(GL_COLOR_BUFFER_BIT);  // Never last frame's leftovers, whatever the view draws.",
         "void gfxGlBeginFrame(int width, int height)\n{\n#ifdef __SWITCH2__\n"
         "    bool hdr_frame = plzHdrRenderBegin(width, height);\n#else\n    bool hdr_frame = false;\n#endif\n"
         "    glViewport(0, 0, width, height);\n    if (!hdr_frame) {\n"
         "        glBindFramebuffer(GL_FRAMEBUFFER, 0);\n        glClearColor(0.0f, 0.0f, 0.0f, 1.0f);\n"
         "        glClear(GL_COLOR_BUFFER_BIT);\n    }")
    edit("gfx_gl.c", "void gfxGlEndFrame(void)\n{\n    flush();",
         "void gfxGlEndFrame(void)\n{\n    flush();\n#ifdef __SWITCH2__\n    plzHdrRenderEnd();\n#endif")

    # Prefer a byte-exact carrier. Keep the existing SDR config as fallback.
    edit("gfx_gl_switch.c", "    if (!eglChooseConfig(g_display, config_attributes, &config, 1, &count) || count == 0)",
         "    const EGLint rgba[] = {EGL_RENDERABLE_TYPE, EGL_OPENGL_ES3_BIT, EGL_RED_SIZE, 8,\n"
         "        EGL_GREEN_SIZE, 8, EGL_BLUE_SIZE, 8, EGL_ALPHA_SIZE, 8, EGL_NONE};\n"
         "    if ((!eglChooseConfig(g_display, rgba, &config, 1, &count) || count == 0) &&\n"
         "        (!eglChooseConfig(g_display, config_attributes, &config, 1, &count) || count == 0))")
    edit("gfx_gl_switch.c", '#include "gfx_gl.h"\n', '#include "gfx_gl.h"\n#include "native_hdr.h"\n')
    edit("gfx_gl_switch.c", "    if (!eglSwapBuffers(g_display, g_surface)) {",
         "    if (eglSwapBuffers(g_display, g_surface)) {\n        plzHdrSwap(true);\n    } else {\n        plzHdrSwap(false);")

    replace_once(tree / "Makefile", "-Wl,--wrap=__syscall_thread_create",
                 "-Wl,--wrap=__syscall_thread_create -Wl,--wrap=gsvCreateImage -Wl,--wrap=vi2PresentLayer")
