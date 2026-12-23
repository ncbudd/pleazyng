"""Install the Pleazyng controller and library into the pinned player."""
from pathlib import Path
import shutil


def replace(path, needle, replacement):
    data = path.read_text()
    if data.count(needle) != 1:
        raise ValueError(f"Unsupported {path.name} at {needle}")
    path.write_text(data.replace(needle, replacement))


def integrate(app):
    shutil.copytree(Path(__file__).parent / "native", app / "include/pleazyng")
    launch = app / "core/src/screens/LaunchScreen.cpp"
    replace(launch, "\nnamespace evo {", '\n#include "pleazyng/hub.hpp"\n\nnamespace evo {')
    replace(launch, "    StatefulScreen::onEnter();", """    StatefulScreen::onEnter();
    if (!plz::hub().loaded) plz::hub().home();""")
    replace(launch, "    StatefulScreen::onExit();", """    plz::hub().leave();
    StatefulScreen::onExit();""")
    replace(launch, "    if (pressed & PadButtons::Triangle) {", """    if (plz::hub().visible) return plz::hub().input(pressed);
    if (pressed & PadButtons::Square) {
        plz::hub().home();
        return true;
    }
    if (pressed & PadButtons::Triangle) {""")
    replace(launch, "    evo_rmlui_launch_params_t params;", """    if (plz::hub().visible) {
        plz::hub().render(framebuffer, width, height);
        return;
    }
    evo_rmlui_launch_params_t params;""")
    replace(launch, "Pick a server below or press Triangle for files and settings",
            "Square for Pleazyng, Triangle for files and settings")
    replace(app / "Makefile", "-std=c++17 $(EXTRA_CFLAGS)",
            "-std=c++17 $(EXTRA_CFLAGS) -I$(PS5_PAYLOAD_SDK)/target/user/homebrew/include/libxml2")
    # Authenticated calls require a verified, fresh connection, even on a LAN.
    # Do not share a previously unverified socket or follow a redirect with credentials.
    net = app / "addons/src/evo_net.c"
    replace(net, "    int redirect_count = 0;", """    int private_request = 0;
    for (int i = 0; headers && i < header_count; ++i)
        if (headers[i] && !strcmp(headers[i], "X-Pleazyng-Private: 1")) private_request = 1;
    int redirect_count = 0;""")
    replace(net, "const int ka = keepalive_on();", """if (private_request && !is_https) return EVO_NET_ERR_INVALID_URL;
        const int ka = !private_request && keepalive_on();""")
    replace(net, "g_tls_verify && !tls_host_is_local(host)", "g_tls_verify && (private_request || !tls_host_is_local(host))")
    replace(net, "tls_session_resume(ssl, host, port);", "if (!private_request) tls_session_resume(ssl, host, port);")
    replace(net, "            size_t loc_len = 0;", """            if (private_request) {
                free(buf);
                return EVO_NET_ERR_REDIRECTS;
            }
            size_t loc_len = 0;""")
    # Live frames change ~12 times a second. Release their stale textures promptly.
    cache = app / "ui_kit/src/evo_hui_screens.cpp"
    replace(cache, "++it->second.idle_frames > 120", '''++it->second.idle_frames >
            (it->first.find(":960x540:") != std::string::npos ? 4 : 120)''')
    package = app.parent.parent / "scripts/package-app.sh"
    copy = '    cp -a "$'+'{EVO}/assets" "$'+'{APPDIR}/assets"'
    replace(package, copy, copy + '''
    cp -an "$REPO_ROOT/streaming/." "$APPDIR/"
    for client in moonlight steam; do
        cmp "$REPO_ROOT/streaming/$client.bin" "$APPDIR/$client.bin"
        "$TOOL" self --inspect --file "$APPDIR/$client.bin" | grep "integrity: valid"
    done''')
    # The IME closes *after* it invokes its callback. Start a follow-up prompt
    # from the next screen update so the closing dialog cannot dismiss it.
    replace(launch, "    m_launchFsm.update(deltaMs);", """    m_launchFsm.update(deltaMs);
    if (plz::hub().visible) plz::hub().update();""")
    keyboard = app / "ui/src/evo_keyboard.c"
    replace(keyboard, "static int                  g_open_number;", """static int g_pleazyng_secret;
static int                  g_open_number;""")
    replace(keyboard, "    if (!g_kb.number) kb_setup_phone();", """    g_kb.secret = g_pleazyng_secret;
    if (!g_kb.number && !g_pleazyng_secret) kb_setup_phone();""")
    replace(keyboard, "if (g_kb_type == EVO_KEYBOARD_TYPE_NATIVE &&",
            "if (!g_pleazyng_secret && g_kb_type == EVO_KEYBOARD_TYPE_NATIVE &&")
    replace(keyboard, "    p.text        = g_kb.buffer;", """    static char mask[KB_MAX_BUF];
    if (g_kb.secret) {
        size_t length = strlen(g_kb.buffer);
        memset(mask, '*', length);
        mask[length] = 0;
    }
    p.text = g_kb.secret ? mask : g_kb.buffer;""")
    replace(keyboard, "    const int was_number = g_kb.number;", """    if (g_kb.secret) memset(g_kb.buffer, 0, sizeof g_kb.buffer);
    const int was_number = g_kb.number;""")
    with keyboard.open("a") as out:
        out.write("""
void pleazyng_secret_input(const char *title, evo_keyboard_cb callback, void *ctx)
{
    g_pleazyng_secret = 1;
    evo_keyboard_open(title, "", 256, callback, ctx);
    g_pleazyng_secret = 0;
}
""")
    # The fossils mirror has occasionally returned a successful response
    # with the wrong bytes. Keep the original version and SHA-256 check.
    replace(app.parent.parent / "Dockerfile", "https://zlib.net/fossils/zlib-",
            "https://github.com/madler/zlib/releases/download/v${ZLIB_NATIVE_VERSION}/zlib-")
    mixer = app / "core/src/services/SoundEffectEngine.cpp"
    replace(mixer, '#include "evo/services/SoundEffectEngine.hpp"',
            '#include "evo/services/SoundEffectEngine.hpp"\n#include "pleazyng/audio.hpp"')
    replace(mixer, "        int effect = m_pendingEffect.exchange(0);", """        int16_t preview[AudioGrain * 2];
        if (plz::previewAudio.take(preview, AudioGrain * 2)) {
            if (sceAudioOutOutput(m_audioHandle, preview) < 0) usleep(2000);
            continue;
        }
        int effect = m_pendingEffect.exchange(0);""")
    # Every provider uses the same opaque ID contract, including IPTV.
    with launch.open("a") as out:
        out.write("""
extern "C" int pleazyng_pin_video(const char* provider,const char* id,const char* title) {
    if (!provider || !id || !*id) return 0;
    auto& hub=plz::hub();
    if (!hub.pin(std::string("evo://")+provider+"/"+id,title?title:"")) return 0;
    hub.home();hub.paneMenu();return 1;
}
""")
    host=app / "core/src/screens/ProviderHostScreen.cpp"
    replace(host, '#include "evo_provider.h"', '''#include "evo_provider.h"
extern "C" int pleazyng_pin_video(const char*,const char*,const char*);''')
    marker='    if ((pressed & PadButtons::Square) && m_providerId != "plex") {'
    replace(host,marker,'''    if ((pressed & PadButtons::L3) && !m_resolving && !m_tunePending && !g_start_running) {
        if (evo_rmlui_provider_get_focused_is_folder())
            toast("MULTIVIEW","Choose a video or channel first");
        else if (pleazyng_pin_video(m_providerId.c_str(),evo_rmlui_provider_get_focused_id(),
                                    evo_rmlui_provider_get_focused_title())) {
            if (sm) sm->navigateTo(ScreenId::MainMenu);
        } else toast("MULTIVIEW","Already selected, no item, or four panes in use");
        return true;
    }
''' + marker)
    # Validate each authenticated book range before appending it. A proxy
    # returning the same first block for every range must not corrupt a file.
    replace(net, "        if (out_status) *out_status = status;\n\n        if (header_end) {",
        """        if (private_request && header_end && status >= 200 && status < 300) {
            for (int i=0; i<header_count; ++i) {
                if (!headers[i] || strncmp(headers[i],"Range: bytes=",13)) continue;
                size_t length=0;
                const char *actual=find_header_val(buf,header_end,"Content-Range",&length);
                const char *wanted=headers[i]+13;
                const size_t n=strlen(wanted);
                if (status!=206 || !actual || length<7+n || strncmp(actual,"bytes ",6) ||
                    strncmp(actual+6,wanted,n) || actual[6+n]!='/') {
                    free(buf);
                    return EVO_NET_ERR_INVALID_URL;
                }
            }
        }
        if (out_status) *out_status = status;

        if (header_end) {""")
    video(app)


def video(app):
    decoder = app / 'media/src/evo_vdec_ffmpeg.c'
    replace(decoder, '#include "evo_dovi.h"', '''#include "evo_dovi.h"
#include "pleazyng/fel.hpp"
#include <stdatomic.h>
static atomic_int plz_fel_auto=1;
static atomic_uint plz_composed, plz_compat;
void pleazyng_fel_set(int enabled){atomic_store(&plz_fel_auto,enabled);}
unsigned pleazyng_fel_count(int used){return used?atomic_load(&plz_composed):atomic_load(&plz_compat);}''')
    replace(decoder, "struct evo_vdec {", """struct evo_vdec {
    plz_fel fel;""")
    replace(decoder, "    int wanted_native =", """    const AVCodecParameters *pc=p->avctx_params;
    const int try_fel=atomic_load(&plz_fel_auto) && pc && p->codec_id==AV_CODEC_ID_HEVC &&
                      evo_dovi_stream_profile(pc)==7;
    int wanted_native =""")
    replace(decoder, "    if (p->backend == EVO_VDEC_BACKEND_NATIVE) {",
            "    if (!try_fel && p->backend == EVO_VDEC_BACKEND_NATIVE) {")
    replace(decoder, "    ffmpeg_apply_tuning(v->ctx, p);", """    v->fel.enabled=try_fel;
    if(try_fel && pc->extradata && pc->extradata_size>=23 && pc->extradata[0]==1)
        v->fel.length_bytes=(pc->extradata[21]&3)+1;
    ffmpeg_apply_tuning(v->ctx, p);""")
    replace(decoder, '    /* Drop the borrowed pointer', '''    if(!ret && v->fel.enabled)plz_fel_feed(&v->fel,flush?NULL:v->pkt);
    /* Drop the borrowed pointer''')
    replace(decoder, """    if (pp_map_avframe(frame, out, pts_us) == 0) {
        if (v->dovi_p5) {""", """    int composed=0;
    if(v->fel.enabled){
        AVFrame *el=plz_fel_take(&v->fel,pts_us);
        const AVFrameSideData *sd=av_frame_get_side_data(frame,AV_FRAME_DATA_DOVI_METADATA);
        if(el && sd && evo_dovi_params_from_av(sd->data,&v->dovi[next_idx])==0){
            AVBufferRef *metadata=av_buffer_ref(sd->buf);
            if(metadata){
                composed=plz_compose(&v->fel,frame,el,(const AVDOVIMetadata *)sd->data);
                av_buffer_unref(&metadata);
            }
        }
        av_frame_free(&el);
        if(composed)atomic_fetch_add(&plz_composed,1);
        else atomic_fetch_add(&plz_compat,1);
    }
    if (pp_map_avframe(frame, out, pts_us) == 0) {
        if(composed){
            // The CPU already applied the base mapping before adding the EL.
            // Retain the RPU colour transform and peak, skip a second reshape.
            for(int c=0;c<3;c++){
                v->dovi[next_idx].lohi[c][0]=0;
                v->dovi[next_idx].lohi[c][1]=1;
                v->dovi[next_idx].lohi[c][2]=0;
            }
            out->dovi=&v->dovi[next_idx];
            out->dovi_size=sizeof(evo_dovi_params);
            out->color_trc=AVCOL_TRC_SMPTE2084;
        }else if (v->dovi_p5) {""")
    replace(decoder, "    if (v->ctx)\n        avcodec_flush_buffers", """    plz_fel_reset(&v->fel,0);
    if (v->ctx)
        avcodec_flush_buffers""")
    replace(decoder, "    if (v->ctx)\n        avcodec_free_context", """    plz_fel_reset(&v->fel,1);
    if (v->ctx)
        avcodec_free_context""")
