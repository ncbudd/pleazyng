"""Expose SDR YUV420P10 planes to the opt-in TV renderer for one render call."""
from pathlib import Path
import shutil


def integrate(tree: Path):
    from install_dv import integrate as compose
    compose(tree)
    path = tree / 'video/out/libmpv_sw.c'
    code = path.read_text()
    anchor = '        if (mp_sws_scale(p->sws, &dst, &src) < 0) {'
    if code.count(anchor) != 1:
        raise ValueError("unexpected libmpv software renderer")
    shutil.copyfile(Path(__file__).with_name("hdr_transfer.h"), path.parent / "hdr_transfer.h")
    code = '#include "hdr_transfer.h"\n#include "video/fmt-conversion.h"\n' + code
    for before, after in (
        ('struct priv {', 'struct priv {\n    struct pz_pool *pz_workers;'),
        ('static void destroy(struct render_backend *ctx)\n{\n    // nop',
         'static void destroy(struct render_backend *ctx)\n{\n    struct priv *p = ctx->priv;\n'
         '    if (p) pz_pool_close(&p->pz_workers);'),
    ):
        if code.count(before) != 1:
            raise ValueError('unexpected pinned software renderer lifetime')
        code = code.replace(before, after)
    code = code.replace(anchor, '''        // Only the app's private render call supplies this synchronous
        // converter. Never retain frame pointers past the current call.
        typedef void (*detail_fn)(uint8_t *, ptrdiff_t, int, int,
                                  uint8_t *const *, const ptrdiff_t *);
        detail_fn *detail = get_mpv_render_param(params, 0x505a, NULL);
        if (detail) {
            if (!*detail || imgfmt2pixfmt(src.imgfmt) != AV_PIX_FMT_YUV420P10LE ||
                dst.imgfmt != IMGFMT_RGBA || src.w != dst.w || src.h != dst.h ||
                src.params.repr.sys != PL_COLOR_SYSTEM_BT_709 ||
                src.params.repr.levels != PL_COLOR_LEVELS_LIMITED ||
                src.params.color.transfer == PL_COLOR_TRC_PQ ||
                src.params.color.transfer == PL_COLOR_TRC_HLG)
                return MPV_ERROR_UNSUPPORTED;
            ptrdiff_t steps[] = {src.stride[0], src.stride[1], src.stride[2]};
            (*detail)(dst.planes[0], dst.stride[0], src.w, src.h, src.planes, steps);
        } else if (dst.imgfmt == IMGFMT_RGBA &&
                   (src.params.color.transfer == PL_COLOR_TRC_PQ ||
                    src.params.color.transfer == PL_COLOR_TRC_HLG)) {
            enum AVPixelFormat fmt = imgfmt2pixfmt(src.imgfmt);
            struct pz_planes planes = {{src.planes[0], src.planes[1], src.planes[2]},
                {src.stride[0], src.stride[1], src.stride[2]}, src.w, src.h, fmt == AV_PIX_FMT_P010LE};
            const float *maxscl = src.params.color.hdr.scene_max;
            float peak = fmaxf(maxscl[0], fmaxf(maxscl[1], maxscl[2]));
            if ((src.dovi && !src.params.no_dovi) || (fmt != AV_PIX_FMT_YUV420P10LE && !planes.p010) ||
                src.params.repr.sys != PL_COLOR_SYSTEM_BT_2020_NC ||
                src.params.color.primaries != PL_COLOR_PRIM_BT_2020 ||
                src.params.repr.levels != PL_COLOR_LEVELS_LIMITED ||
                !pz_render_sdr(&p->pz_workers, &planes, src.params.color.transfer == PL_COLOR_TRC_HLG, peak,
                               dst.planes[0], dst.stride[0], dst.w, dst.h))
                return MPV_ERROR_UNSUPPORTED;
        } else if (mp_sws_scale(p->sws, &dst, &src) < 0) {''')
    code += """
__attribute__((visibility("default"))) int mpv_pleazyng_detail_abi(void);
int mpv_pleazyng_detail_abi(void) { return 1; }
"""
    path.write_text(code)
