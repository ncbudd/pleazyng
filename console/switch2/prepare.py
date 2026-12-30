"""Build the Switch 2 edition on the reviewed, MIT-licensed KaiVideo source."""
from pathlib import Path
import re
import shutil
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "console/video"))
from extract import generate

tree = Path(sys.argv[1])
src = tree / "source"
generate(src / "portable_fel.h")
shutil.copy(ROOT / "console/video/fel.h", src)
shutil.copy(ROOT / "ps5/native/dv_base.h", src)


def edit(name, old, new):
    file = src / name
    text = file.read_text()
    if text.count(old) != 1:
        raise ValueError(f"Review integration point in {file.name} {old!r}")
    file.write_text(text.replace(old, new))


# The upstream installer must never overwrite this package or read another
# app's configuration. Keep spaces and format directives in translated keys.
for file in [*src.glob("*.[ch]"), *tree.glob("data/lang_*.txt")]:
    text = file.read_text()
    text = text.replace("KaiVideo", "Pleazyng").replace("kaivideo", "pleazyng")
    file.write_text(text.replace("mizuiroame/pleazyng", "snapetech-org/pleazyng"))
for file in ["updatefetch.c", "app_update.c"]:
    (src / file).unlink()
(src / "distribution.c").write_text(r'''
#include <stdio.h>
#include "app.h"
void appStartUpdates(App *app, const char *path) { (void)app; (void)path; }
void appStopUpdates(void) {}
void appUpdatesTick(App *app, uint64_t now) { (void)app; (void)now; }
void appUpdatesActivate(App *app, uint64_t now) {
    appShowMessage(app, "github.com/snapetech-org/pleazyng/releases", now);
}
void appUpdatesValue(const App *app, int row, char *out, size_t size) {
    (void)app; (void)row;
    snprintf(out, size, "GitHub Releases");
}
''')
edit("settings.c", "SETTING_CREDITS, SETTING_UPDATE_AUTO, SETTING_UPDATE_NOW", "SETTING_CREDITS, SETTING_UPDATE_NOW")
edit("settings.c", 'N_("Look for an update")', 'N_("Get Pleazyng updates")')
edit("ui_settings.c", "Open source (MIT)", "Pleazyng (GPLv3)")
edit("ui_settings.c", "Free and open source under the MIT license.",
     "Pleazyng (GPLv3) includes KaiVideo by Mizuiro (MIT).")
edit("ui_brand.c", 'T("Made by")' + ', COLOR_DIM', '"Based on", COLOR_DIM')
edit("ui_brand.c", 'T("Made by")', '"Based on"')
edit("main.c", 'appLog("%s: %s; %s", path,', 'appLog("%s; %s",')
edit("settings.h", "    SETTING_COUNT,", "    SETTING_FEL,\n    SETTING_COUNT,")
edit("settings.h", "bool hdr_to_sdr;", "bool fel_auto;\n    bool hdr_to_sdr;")
edit("settings.c", 'N_("HDR to SDR colors"), N_("Profile"),',
     'N_("HDR to SDR colors"), N_("Profile"), N_("Dolby Vision FEL"),')
edit("settings.c", "SETTING_HDR, SETTING_JF_QUALITY", "SETTING_HDR, SETTING_FEL, SETTING_JF_QUALITY")
edit("settings.c", "c->hdr_to_sdr = true;", "c->hdr_to_sdr = true;\n    c->fel_auto = true;")
edit("settings.c", 'else if (isKey(line, length, "hdr_to_sdr"))',
     'else if (isKey(line, length, "fel_auto"))\n        c->fel_auto = strcmp(value, "0") != 0;\n    else if (isKey(line, length, "hdr_to_sdr"))')
edit("settings.c", 'fprintf(f, "faster_4k=', 'fprintf(f, "fel_auto=%d\\n", c->fel_auto);\n    fprintf(f, "faster_4k=')
edit("settings.c", "row == SETTING_HDR;", "row == SETTING_HDR || row == SETTING_FEL;")
edit("settings.c", "case SETTING_HDR: c->", "case SETTING_FEL: c->fel_auto = !c->fel_auto; break;\n    case SETTING_HDR: c->")
edit("settings.c", "case SETTING_HDR: snprintf", 'case SETTING_FEL: snprintf(out, size, "%s", c->fel_auto ? "Auto" : T("Off")); break;\n    case SETTING_HDR: snprintf')
for name in ["main.c", "app_settings.c", "video.h", "video.c"]:
    file = src / name
    text = file.read_text()
    text = re.sub(r'videoSetPlayback\((app(?:->|\.)config)\.faster_4k, \1\.hdr_to_sdr\)',
                  r'videoSetPlayback(\1.faster_4k, \1.hdr_to_sdr, \1.fel_auto)', text)
    text = text.replace("videoSetPlayback(int faster_4k, bool hdr_to_sdr)",
                        "videoSetPlayback(int faster_4k, bool hdr_to_sdr, bool fel_auto)")
    file.write_text(text)
edit("app_settings.c", "row == SETTING_HDR)", "row == SETTING_HDR || row == SETTING_FEL)")
edit("video.c", "static bool g_hdr_convert = true;", "static bool g_fel_auto = true, g_hdr_convert = true;")
edit("video.c", "g_hdr_convert = hdr_to_sdr;", "g_hdr_convert = hdr_to_sdr;\n    g_fel_auto = fel_auto;")

# Store the RPU colour transform in the matching queue slot, never globally.
edit("gfx.h", "// A decoded video frame: NV12", """typedef struct {
    bool used;
    float input[9], linear[9], offset[3];
} PlzColor;
bool plzHdrShaderReady(void);
// A decoded video frame: NV12""")
edit("gfx.h", "float hdr_peak;", "PlzColor plz;\n    float hdr_peak;")
edit("video.c", '#include "video.h"', '#include "video.h"\n#include "fel.h"')
edit("video.c", "} Slot;", "    PlzColor plz;\n} Slot;")
edit("video.c", "char description[96];", """char description[96], enhanced[128];
    PlzLayers layers;
    PlzColor transform;
    int dv_profile;""")
edit("video.c", "s->pts_ns = pts_ns;\n    *copy_ms", "s->plz = v->transform;\n    s->pts_ns = pts_ns;\n    *copy_ms")
edit("video.c", ".hdr = hdr, .hdr_peak = hdr_peak,", ".hdr = hdr, .hdr_peak = hdr_peak, .plz = v->shown.plz,")
edit("video.c", "return v->description;", "return v->shown.plz.used ? v->enhanced : v->description;")
edit("video.c", "    openHdr(v, par);", r"""
    const AVPacketSideData *dv = av_packet_side_data_get(par->coded_side_data, par->nb_coded_side_data, AV_PKT_DATA_DOVI_CONF);
    if (dv) {
        const AVDOVIDecoderConfigurationRecord *r = dv->size >= sizeof(*r) ? (const void *)dv->data : NULL;
        const enum AVColorTransferCharacteristic transfer = plz_compatible_transfer(r);
        if (transfer == AVCOL_TRC_UNSPECIFIED ||
            (par->color_trc != AVCOL_TRC_UNSPECIFIED && par->color_trc != transfer)) {
            snprintf(error, error_size, "Dolby Vision needs a compatible server conversion for this file.");
            videoClose(v);
            return NULL;
        }
        par->color_trc = transfer;
        v->dv_profile = r->dv_profile;
        plz_layers_clear(&v->layers);
        v->layers.enabled = g_fel_auto && !max_threads && g_hdr_convert && plzHdrShaderReady() &&
                            par->codec_id == AV_CODEC_ID_HEVC && r->dv_profile == 7;
        if (par->extradata_size >= 23 && par->extradata[0] == 1)
            v->layers.lengths = 1 + (par->extradata[21] & 3);
    }
    openHdr(v, par);""")
edit("video.c", "    if (v->software && !max_threads)", r"""
    if (v->dv_profile) {
        snprintf(v->enhanced, sizeof(v->enhanced), "%s / P7 FEL + RPU", v->description);
        size_t len = strlen(v->description);
        snprintf(v->description + len, sizeof(v->description) - len, " / P%d base", v->dv_profile);
    }
    if (v->software && !max_threads)""")
edit("video.c", "    if (last)\n        avcodec_send_packet(v->software, NULL);", """    if (sent == 0) plz_layers_send(&v->layers, p, v->time_base);
    if (last) plz_layers_send(&v->layers, NULL, v->time_base);
    if (last)
        avcodec_send_packet(v->software, NULL);""")
edit("video.c", "avcodec_flush_buffers(v->software);", "plz_layers_clear(&v->layers);\n        avcodec_flush_buffers(v->software);")
edit("video.c", "avcodec_free_context(&v->software);", "plz_layers_clear(&v->layers);\n    avcodec_free_context(&v->software);")
edit("video.c", "static bool takeSoftwareFrames(Video *v)", r"""
static bool plzColor(PlzColor *out, const AVFrame *f) {
    const AVFrameSideData *sd = av_frame_get_side_data(f, AV_FRAME_DATA_DOVI_METADATA);
    if (!sd) return false;
    const AVDOVIColorMetadata *m = av_dovi_get_color((const AVDOVIMetadata *)sd->data);
    // BT.2020 inverse HPE transform, without crosstalk (libplacebo colorspace.c).
    const float rgb[9] = {3.064397f,-2.165961f,.101557f,-.656131f,1.785569f,-.129440f,.017361f,-.047245f,1.029889f};
    for (int i = 0; i < 3; i++) {
        float off = av_q2d(m->ycc_to_rgb_offset[i]);
        if (!isfinite(off) || fabsf(off) > 1) return false;
        out->offset[i] = off;
        for (int j = 0; j < 3; j++) {
            float a = av_q2d(m->ycc_to_rgb_matrix[3*i+j]), b = 0;
            for (int k = 0; k < 3; k++) b += rgb[3*i+k] * av_q2d(m->rgb_to_lms_matrix[3*k+j]);
            if (!isfinite(a) || !isfinite(b) || fabsf(a) > 16 || fabsf(b) > 16) return false;
            out->input[3*j+i] = a;
            out->linear[3*j+i] = b;
        }
    }
    return true;
}

static bool takeSoftwareFrames(Video *v)""")
edit("video.c", "        bool ok = handleSoftwareFrame(v, f, pts_ns);", """        v->transform.used = false;
        if (v->layers.enabled && pts_ns >= v->skip_until_ns) {
            pthread_mutex_lock(&v->lock);
            int64_t clock = v->clock_ns;
            pthread_mutex_unlock(&v->lock);
            if (clock != SWFRAME_NO_CLOCK && clock > pts_ns && clock - pts_ns > 2 * v->frame_ns) {
                if (++v->layers.late >= 4) plz_layers_suspend(&v->layers);
            } else {
                v->layers.late = 0;
                v->transform.used = plzColor(&v->transform, f) && plz_layers_apply(&v->layers, f);
            }
        }
        bool ok = handleSoftwareFrame(v, f, pts_ns);""")
edit("gfx_gl.c", "static VideoProgram g_video_sdr, g_video_hdr;", """static VideoProgram g_video_sdr, g_video_hdr;
bool plzHdrShaderReady(void) { return g_video_hdr.program != 0; }""")
edit("gfx_gl.c", '    "uniform int hlg;', r'''    "uniform int enhanced;\n"
    "uniform mat3 opponent, linearRGB;\n"
    "uniform int hlg;''')
edit("gfx_gl.c", "clamp(YUV_2020 * yuv", "clamp(enhanced == 1 ? opponent * yuv : YUV_2020 * yuv")
edit("gfx_gl.c", "max(TO_709 * nits", "max(TO_709 * (enhanced == 1 ? linearRGB * nits : nits)")
edit("gfx_gl.c", "        HdrParams p = hdrParams(", """        glUniform1i(glGetUniformLocation(vp->program, "enhanced"), frame->plz.used);
        if (frame->plz.used) {
            glUniformMatrix3fv(glGetUniformLocation(vp->program, "opponent"), 1, GL_FALSE, frame->plz.input);
            glUniformMatrix3fv(glGetUniformLocation(vp->program, "linearRGB"), 1, GL_FALSE, frame->plz.linear);
        }
        HdrParams p = hdrParams(""")
edit("gfx_gl.c", "    if (frame->full_range) {", """    if (hdr && frame->plz.used) {
        glUniform3f(vp->offset, frame->plz.offset[0]*256/255, frame->plz.offset[1]*256/255, frame->plz.offset[2]*256/255);
        glUniform3f(vp->scale, 255.f/256, 255.f/256, 255.f/256);
    } else if (frame->full_range) {""")

caps = (ROOT / 'console/common/console_caps.hpp').read_text()
pixel_rate = int(re.search(r'kPixelRate\s*=\s*(\d+)ULL', caps).group(1))
# viddec's service-wide pixel limit is separate from the per-decoder fps cap.
# Reject impossible configurations before requesting the 4K work allocation.
edit("video.c", "    Result rc = videoDecoderCreate(", """    if (fps > VIDEO_DECODER_MAX_FRAME_RATE ||
        (fps > 0 && (double)config.width * config.height * fps > PIXEL_RATE.0)) {
        snprintf(error, error_size, "Video exceeds the Switch 2 hardware limit. Select server conversion.");
        return false;
    }
    Result rc = videoDecoderCreate(""".replace("PIXEL_RATE", str(pixel_rate)))
edit("video.c", "    v->width = par->width & ~1;", """    if (par->width < 2 || par->height < 2 || par->width > 4096 || par->height > 2304 ||
        (int64_t)par->width * par->height > 4096LL * 2160) {
        snprintf(error, error_size, "Unsupported frame size. Select server conversion.");
        videoClose(v);
        return NULL;
    }
    v->width = par->width & ~1;""")
