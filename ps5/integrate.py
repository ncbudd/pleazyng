"""Install the Pleazyng controller and library into the pinned player."""
from pathlib import Path
import shutil
import re


def replace(path, needle, replacement):
    data = path.read_text()
    if data.count(needle) != 1:
        raise ValueError(f"Unsupported {path.name} at {needle}")
    path.write_text(data.replace(needle, replacement))


def tabs(target):
    root=Path(__file__).resolve().parents[1]
    file=root / "lib/navigation/navigation_tabs.dart"
    block=file.read_text().split("const allNavigationTabs = [",1)[1].split("];",1)[0]
    ids=re.findall(r"id:\s*NavigationTabId\.(\w+)",block)
    source=(root / "ps5/native/hub.hpp").read_text()
    supported=re.findall(r'if\(id=="(\w+)"\)\s*(?:add|\{)',source.split("for(string id:pleazyng_tv_tabs){",1)[1])
    if sorted(ids)!=sorted(supported) or len(set(ids))!=len(ids) or not ids:
        raise ValueError(f"Missing or obsolete PS5 navigation route: {ids}, {supported}")
    target.write_text("// Generated from allNavigationTabs\n#pragma once\n"
                      "inline constexpr const char *pleazyng_tv_tabs[]={"+
                      ",".join('"'+name+'"' for name in ids)+"};\n")


def integrate(app):
    shutil.copytree(Path(__file__).parent / "native", app / "include/pleazyng")
    tabs(app / "include/pleazyng/tabs.hpp")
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
    # The image viewer passes its pixel pointer as a tag. Expire its stale
    # frames promptly at any resolution, leaving the cover cache alone.
    cache = app / "ui_kit/src/evo_hui_screens.cpp"
    replace(cache, '"px:%p:%dx%d:%llx:%llx", static_cast<const void *>(data)',
            'tag == reinterpret_cast<std::uint64_t>(data) ? "px:view:%p:%dx%d:%llx:%llx" : "px:%p:%dx%d:%llx:%llx", static_cast<const void *>(data)')
    replace(cache, "++it->second.idle_frames > 120", '''++it->second.idle_frames >
            (it->first.compare(0, 8, "px:view:") == 0 ? 4 : 120)''')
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
    navigation(app)
    gaming(app)
    with (app / 'addons/src/addon_emby.c').open('a') as out:
        out.write("""
int pleazyng_jellyfin_books(char *base,size_t n,char *auth,size_t cap,char *user,size_t uid){
    ms_client_t *client=ms_client(MS_JELLYFIN);
    if(!client || !client->cfg.use_https || !ms_is_signed_in(client))return 0;
    ms_base(client,base,n);
    ms_auth_header(client,1,auth,cap);
    snprintf(user,uid,"%s",client->cfg.user_id);
    return 1;
}
""")
    replace(package, '    WANT="${TFLAGS[*]} ${APP_DEFS}"', '''    CC="$TCC" AR="$AR" bash "$REPO_ROOT/scripts/pleazyng-unarr.sh" "$REPO_ROOT/third_party/unarr" "$BUILD/unarr"
    ARCHIVE_GROUP+=("$BUILD/unarr/libunarr.a" "$HB/lib/libarchive.a" "$HB/lib/libwebp.a" "$HB/lib/libsharpyuv.a")
    WANT="${TFLAGS[*]} ${APP_DEFS} -I$BUILD/unarr"''')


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
    motion(app, decoder)
    main10(app,decoder)


def motion(app, decoder):
    service = app / 'core/src/services/SettingsService.cpp'
    settings = app / 'core/src/screens/SettingsScreen.cpp'
    replace(app / "core/include/evo/Common.hpp", "High = 2    // quarter-pel search, full-strength warp",
            "High = 2,   // quarter-pel search, full-strength warp\n    Neural = 3")
    replace(service, 'case MotionSmoothing::High: return "HIGH";',
            'case MotionSmoothing::High: return "HIGH";\n        case MotionSmoothing::Neural: return "NEURAL";')
    replace(service, 'rawMotionSmoothing <= 2','rawMotionSmoothing <= 3')
    replace(service, '#include "evo_vdec.h"', '#include "evo_vdec.h"\nextern "C" void pleazyng_neural_set(int);')
    replace(service, 'bool SettingsService::saveSettings() {', '''bool SettingsService::saveSettings() {
    pleazyng_neural_set(m_motionSmoothing==MotionSmoothing::Neural);''')
    replace(service, '    if (schema < kSettingsSchema) saveSettings();', '''    pleazyng_neural_set(m_motionSmoothing==MotionSmoothing::Neural);
    if (schema < kSettingsSchema) saveSettings();''')
    replace(settings, '24 -> 60 FPS ON THE GPU - SOFT EDGES AND HALOES AROUND FAST MOTION',
            'LOW / HIGH ON GPU. NEURAL ON CPU FOR 20-30 FPS SDR UP TO 1080P. REOPEN VIDEO.')
    replace(settings, '''"../icons/icon_wind.png", 3, static_cast<int>(settings->getMotionSmoothing()));
        for (int i = 0; i < 3; ++i)''','''"../icons/icon_wind.png", 4, static_cast<int>(settings->getMotionSmoothing()));
        for (int i = 0; i < 4; ++i)''')
    replace(app / 'core/src/Application.cpp', 'evo_agc_motion_smoothing_set_mode(static_cast<int>(m_settingsService->getMotionSmoothing()));',
            '''evo_agc_motion_smoothing_set_mode(m_settingsService->getMotionSmoothing()==MotionSmoothing::Neural
                    ? 0 : static_cast<int>(m_settingsService->getMotionSmoothing()));''')
    replace(decoder, 'static atomic_int plz_fel_auto=1;', '''#include "pleazyng/motion.hpp"
static atomic_int plz_neural;
static atomic_uint plz_generated;
void pleazyng_neural_set(int mode){atomic_store(&plz_neural,mode);}
unsigned pleazyng_neural_count(void){return atomic_load(&plz_generated);}
static atomic_int plz_fel_auto=1;''')
    replace(decoder, '    plz_fel fel;', '    plz_fel fel;\n    plz_motion motion;')
    replace(decoder, '    if (p->backend', '''    const int neural=atomic_load(&plz_neural) && pc && p->width>0 && p->width<=1920 &&
        p->height>0 && p->height<=1088 && pc->format==AV_PIX_FMT_YUV420P &&
        pc->color_trc!=AVCOL_TRC_SMPTE2084 && pc->color_trc!=AVCOL_TRC_ARIB_STD_B67 &&
        !evo_dovi_stream_profile(pc);
    if (!neural && p->backend''')
    replace(decoder, '    v->fel.enabled=try_fel;', '    v->motion.enabled=neural;\n    v->fel.enabled=try_fel;')
    replace(decoder, '    int next_idx = (v->frame_idx + 1)', '''    if(v->motion.queued){
        v->motion.queued=0;
        AVFrame *pending=v->frames[v->frame_idx];
        return pp_map_avframe(pending,out,v->motion.last)==0?1:2;
    }
    int next_idx = (v->frame_idx + 1)''')
    replace(decoder, '    int composed=0;', '''    if(plz_interpolate(&v->motion,frame,pts_us)){
        AVFrame *middle=v->motion.middle;
        if(pp_map_avframe(middle,out,middle->pts)==0){
            v->motion.queued=1;
            atomic_fetch_add(&plz_generated,1);
            return 1;
        }
    }
    int composed=0;''')
    for closing in (0,1):
        call=f'    plz_fel_reset(&v->fel,{closing});'
        replace(decoder, call, '    plz_motion_reset(&v->motion);\n'+call)


def navigation(app):
    launch=app / 'core/src/screens/LaunchScreen.cpp'
    view=app / 'ui_kit/src/evo_hui_screens.cpp'
    replace(launch, '    if (plz::hub().visible) {\n        plz::hub().render',
            '    if (plz::hub().visible && !plz::hub().rail()) {\n        plz::hub().render')
    replace(launch, 'railFocused = sm->isRailFocused();',
            'railFocused = sm->isRailFocused() || plz::hub().rail();')
    replace(launch, '                sm->setRailFocused(true);', '                plz::hub().home();')
    with launch.open('a') as out:
        out.write("""
extern "C" int pleazyng_drawer(int *cursor,const char **titles,const char **icons,const char **detail){
    auto &hub=plz::hub();
    if(!hub.rail())return 0;
    auto &page=hub.page;
    int n=std::min(11,(int)page.rows.size());
    int start=std::clamp(page.pos-5,0,(int)page.rows.size()-n);
    for(int i=0;i<n;i++){
        titles[i]=page.rows[start+i].label.c_str();
        icons[i]=page.rows[start+i].badge.c_str();
    }
    *cursor=page.pos-start;*detail=page.rows[page.pos].detail.c_str();
    return n;
}
""")
    replace(view,'#include "evo_hui_screens.hpp"', '''#include "evo_hui_screens.hpp"
extern "C" int pleazyng_drawer(int*,const char**,const char**,const char**);''')
    marker='\n}\n\n/* -------------------------------------------------------------------- list */'
    replace(view,marker,'''
    const char *entries[11], *icons[11], *detail=nullptr;
    int current=0,n=pleazyng_drawer(&current,entries,icons,&detail);
    if(n){
        list.rounded_rect({0,0,1920,1080},0,Color::rgb(0x02060d,0.44f));
        list.rounded_rect({-24,0,540,1080},24,Color::rgb(0x10141d,0.99f));
        ui::text(list,fonts.semibold,"PLEAZYNG",68,93,30,p.accent,Align::left,4.f);
        for(int i=0;i<n;i++){
            const float y=140.f+69.f*i;
            if(i==current)list.rounded_rect({46,y,425,60},16,kWhite);
            if(auto icon=ctx.textures.icon(std::string("../icons/")+icons[i]+".png"))
                list.image(icon,{73,y+14,32,32},::hui::gfx::kFullUv,i==current?kInk:p.accent);
            ui::text(list,fonts.semibold,fit(fonts.semibold,entries[i],26,312),129,y+39,26,
                     i==current?kInk:kWhite);
        }
        ui::text(list,fonts.regular,fit(fonts.regular,detail,21,401),68,939,21,p.text_muted);
        ui::text(list,fonts.semibold,"L1  Home       R1  Settings",68,999,20,p.accent);
    }''' + marker)


def gaming(app):
    launch=app / "core/src/screens/LaunchScreen.cpp"
    with launch.open("a") as out:
        out.write("""
extern "C" bool pleazyng_game_input(uint32_t buttons,int lx,int ly,int rx,int ry,int lt,int rt){
    return plz::hub().gamePad(buttons,lx,ly,rx,ry,lt,rt);
}
""")
    application=app / "core/src/Application.cpp"
    replace(application,'#include "evo/Application.hpp"','''#include "evo/Application.hpp"
extern "C" bool pleazyng_game_input(uint32_t,int,int,int,int,int,int);''')
    replace(application,'            if (evo_browser_bps5_owns_pad()) {','''            if (pleazyng_game_input(padData.buttons,padData.leftStick.x,padData.leftStick.y,
                    padData.rightStick.x,padData.rightStick.y,padData.analogButtons.l2,padData.analogButtons.r2)) {
                pressed=held=released=0;
            } else if (evo_browser_bps5_owns_pad()) {''')
    # Only game polls opt in. Preserve the gateway's media sequence in the
    # callback so acknowledgments correspond to the decoded picture or clip.
    net=app / "addons/src/evo_net.c"
    marker="            if (out_body) {\n                *out_body = body;"
    replace(net,marker,'''            if(private_request && status==200 && header_count==3 && headers[2] &&
               (!strcmp(headers[2],"X-Pleazyng-Sequence: frame") || !strcmp(headers[2],"X-Pleazyng-Sequence: audio"))){
                size_t n=0;
                const char *name=strstr(headers[2],"audio")?"X-Audio-Sequence":"X-Frame-Sequence";
                const char *v=find_header_val(buf,header_end,name,&n);
                uint64_t seq=0;
                if(v && n && n<=18)for(size_t j=0;j<n;++j){
                    if(v[j]<'0'||v[j]>'9'){seq=0;break;}
                    seq=seq*10+(v[j]-'0');
                }
                if(!seq || body_len>(512u<<10)){free(body);free(buf);return EVO_NET_ERR_HTTP;}
                char *packet=realloc(body,body_len+9);
                if(!packet){free(body);free(buf);return EVO_NET_ERR_MEM;}
                body=packet;
                memmove(body+8,body,body_len);
                memcpy(body,&seq,8);
                body_len+=8;body[body_len]=0;
            }
''' + marker)


def main10(app, decoder):
    source=app / 'media/src/evo_vdec_native.c'
    parser=app / 'media/src/evo_dovi.c'
    replace(decoder,'static atomic_uint plz_composed, plz_compat;','''static atomic_uint plz_composed, plz_compat;
int pleazyng_fel_enabled(void){return atomic_load(&plz_fel_auto);}
void pleazyng_fel_note(int active){
    if(active)atomic_fetch_add(&plz_composed,1);
    else atomic_fetch_add(&plz_compat,1);
}''')
    # Keep a separate per-frame metadata object only for the Profile 7 path.
    replace(parser,'int evo_dovi_parse_annexb(evo_dovi_parser *p, const uint8_t *au, int size,\n                          evo_dovi_params *out)',
            '''int pleazyng_parse_metadata(evo_dovi_parser *p,const uint8_t *au,int size,
                            evo_dovi_params *out,AVDOVIMetadata **metadata)''')
    replace(parser,'            av_free(md);','''            if(metadata && !rc)*metadata=md;
            else av_free(md);''')
    with parser.open('a') as out:
        out.write("""
int evo_dovi_parse_annexb(evo_dovi_parser *p,const uint8_t *au,int size,evo_dovi_params *out){
    return pleazyng_parse_metadata(p,au,size,out,NULL);
}
""")
    replace(source,'#include "evo_dovi.h"','''#include "evo_dovi.h"
#include "pleazyng/native_video.hpp"
extern int pleazyng_fel_enabled(void);
extern void pleazyng_fel_note(int);
extern int pleazyng_parse_metadata(evo_dovi_parser *,const uint8_t *,int,evo_dovi_params *,AVDOVIMetadata **);''')
    replace(source,'struct dovi_entry {','''struct dovi_entry {
    AVDOVIMetadata *metadata;''')
    replace(source,'struct evo_vdec_native {','''struct evo_vdec_native {
    plz_fel fel;
    AVFrame *display;
    evo_dovi_params reconstructed;''')
    replace(source,'    int rc = evo_dovi_parse_annexb(n->dovi, au, size, &e->p);','''    av_freep(&e->metadata);
    if(n->fel.enabled){
        AVPacket input={.data=(uint8_t*)au,.size=size,.pts=pts,.dts=AV_NOPTS_VALUE};
        plz_fel_feed(&n->fel,&input);
    }
    int rc=pleazyng_parse_metadata(n->dovi,au,size,&e->p,n->fel.enabled?&e->metadata:NULL);''')
    replace(source,'            evo_dovi_parser_set_map_only(n->dovi, 1);','''            n->fel.enabled=pleazyng_fel_enabled() && evo_dovi_stream_profile(par)==7;
            evo_dovi_parser_set_map_only(n->dovi, 1);''')
    replace(source,'        drain_decoder(v);\n        v->flushing = 1;','''        plz_fel_feed(&v->fel,NULL);
        drain_decoder(v);
        v->flushing = 1;''')
    replace(source,'    best->used = 0;', '''    if(v->fel.enabled){
        AVFrame *el=plz_fel_take(&v->fel,best->pts);
        int used=0;
        for(unsigned k=1;el && k<=DOVI_RING;k++){
            struct dovi_entry *e=&v->dovi_ring[(v->dovi_head-k)%DOVI_RING];
            if(!e->valid || e->pts!=best->pts || !e->metadata)continue;
            evo_dovi_params *p=&v->reconstructed;
            if(evo_dovi_params_from_av(e->metadata,p)==0 &&
               plz_copy_main10(&v->display,out) && plz_compose(&v->fel,v->display,el,e->metadata)){
                for(int i=0;i<3;i++){
                    p->lohi[i][0]=0;p->lohi[i][1]=1;p->lohi[i][2]=0;
                    out->planes[i]=v->display->data[i];
                    out->strides[i]=v->display->linesize[i];
                }
                out->format=PP_FRAME_YUV420P10;out->coded_height=0;
                out->dovi=p;out->dovi_size=sizeof(*p);out->color_trc=AVCOL_TRC_SMPTE2084;
                used=1;
            }
            av_freep(&e->metadata);
            break;
        }
        av_frame_free(&el);
        pleazyng_fel_note(used);
    }
    best->used = 0;''')
    replace(source,'        evo_dovi_parser_flush(v->dovi);','''        plz_fel_reset(&v->fel,0);
        for(int i=0;i<DOVI_RING;i++)av_freep(&v->dovi_ring[i].metadata);
        evo_dovi_parser_flush(v->dovi);''')
    replace(source,'    free(v->dovi_ring);','''    plz_fel_reset(&v->fel,1);
    av_frame_free(&v->display);
    if(v->dovi_ring)for(int i=0;i<DOVI_RING;i++)av_freep(&v->dovi_ring[i].metadata);
    free(v->dovi_ring);''')
