// SPDX-License-Identifier: GPL-3.0-or-later
#include <pthread.h>
#include <stdatomic.h>
#include <jansson.h>
#include <stdlib.h>
#include <string.h>
#include "app.h"
#include "extras.h"
#include "direct_client.h"
#include "font.h"
#include "net.h"
#include "keyboard_system.h"
#include "image_config.h"
#include "stb_image.h"
#include "game_wire.h"
#include "game_avc.h"

static struct {
    char base[272],auth[80],queue[12][160],last[160];
    unsigned count,threads;
    int w,h;
    bool connected,analog,avc;
    atomic_bool quit,error;
    pthread_t workers[3];
    uint32_t *ready,*shown;
    int shownW,shownH;
} game;
static pthread_mutex_t guard=PTHREAD_MUTEX_INITIALIZER;
static const char *message;
static bool post(NetClient *client,const char *op,const char *json,uint64_t *seq,NetResponse *response) {
    char url[320];
    snprintf(url,sizeof url,"%s/roku/%s",game.base,op);
    NetRequest r={.url=url,.authorization=game.auth,.post_json=json,.timeout_s=3,
                  .gateway=true,.game_sequence=seq};
    return netFetchText(client,&r,seq?(game.avc?PLZ_BATCH_MAX:512*1024):4096,response);
}
// Static, page-aligned buffers outlive the device queue, including a cancelled session.
static void sound(const char *pcm,size_t size) {
    static AudioOutBuffer b[3];
    static _Alignas(4096) uint8_t samples[3][20480];
    if(audoutGetSampleRate()!=48000)return;
    for(int i=0;i<3;i++) {
        bool busy=true;
        if(b[i].buffer && (R_FAILED(audoutContainsAudioOutBuffer(&b[i],&busy))||busy))continue;
        b[i]=(AudioOutBuffer){.buffer=samples[i],.buffer_size=20480,.data_size=size};
        memcpy(samples[i],pcm,size);
        audoutAppendAudioOutBuffer(&b[i]);return;
    }
}
static void *worker(void *arg) {
    int kind=(int)(intptr_t)arg;
    NetClient *client=netClientOpen();
    PlzAVC decoder={0};
    uint64_t last=0;
    while(client&&!game.quit) {
        char body[160]={0};
        NetResponse response;
        if(kind==1) {
            pthread_mutex_lock(&guard);
            if(game.count) {
                strcpy(body,game.queue[0]);
                --game.count;
                memmove(game.queue[0],game.queue[1],game.count*sizeof game.queue[0]);
            }
            pthread_mutex_unlock(&guard);
            if(!body[0]){svcSleepThread(2000000);continue;}
            if(!post(client,"input",body,NULL,&response))break;
            netResponseFree(&response);continue;
        }
        uint64_t seq=0;
        snprintf(body,sizeof body,"{\"after\":%llu}",(unsigned long long)last);
        if(!post(client,kind?"audio":"frame",body,&seq,&response))break;
        if(response.status==204){netResponseFree(&response);continue;}
        uint8_t *bytes=(uint8_t*)response.data;
        int avc=!kind && game.avc;
        int valid=avc ? seq>last && plz_avc_decode(&decoder,bytes,response.size,seq-last) :
                        plz_media(bytes,response.size,seq,last,kind);
        if(valid && kind)sound(response.data+44,19200);
        if(valid && !kind) {
            int w,h,c;
            uint32_t *image=NULL;
            if(avc) {
                w=decoder.latest->width;h=decoder.latest->height;
                image=malloc((size_t)w*h*4);
                if(image)plz_game_pixels(decoder.latest,(uint8_t*)image,0);
            } else if(stbi_info_from_memory(bytes,response.size,&w,&h,&c)&&w>0&&h>0&&w<=1280&&h<=720)
                image=(uint32_t*)stbi_load_from_memory(bytes,response.size,&w,&h,&c,4);
            if(!image)valid=0;
            else {
                pthread_mutex_lock(&guard);
                stbi_image_free(game.ready);
                game.ready=image;game.w=w;game.h=h;
                pthread_mutex_unlock(&guard);
            }
        }
        netResponseFree(&response);
        if(!valid)break;
        last=seq;
    }
    plz_avc_close(&decoder);
    if(!game.quit)game.error=true;
    if(client)netClientClose(client);
    return NULL;
}
#include "game_library.h"
#include "direct_game.h"
void plzEndGame(void) {
    if(!game.connected)return;
    game.quit=true;
    if(pc.client)plz_direct_cancel(pc.client);
    for(unsigned i=0;i<game.threads;++i)pthread_join(game.workers[i],NULL);
    NetClient *c=pc.client?NULL:netClientOpen();
    if(pc.client){plz_direct_free(pc.client);pc.client=NULL;}
    NetResponse response;
    if(c) {
        if(post(c,"end","{}",NULL,&response))netResponseFree(&response);
        netClientClose(c);
    }
    if(game.shown)gfxImageChanged(game.shown);
    stbi_image_free(game.shown);stbi_image_free(game.ready);
    bool flushed=false;audoutFlushAudioOutBuffers(&flushed);
    memset(&game,0,sizeof game);netExit();
}
static void launch(int moon) {
    char key[96]={0};
    message="Enter an HTTPS gateway origin and a 64-character gateway key.";
    if(systemKeyboardInput("Pleazyng gateway • HTTPS origin","https://",game.base,sizeof game.base,264)!=SYSTEM_KEYBOARD_OK ||
       !plz_gateway(game.base)||systemKeyboardPassword("Gateway key",key,sizeof key,64)!=SYSTEM_KEYBOARD_OK||
       !plz_key(key)||!netInit())return;
    snprintf(game.auth,sizeof game.auth,"Bearer %.64s",key);memset(key,0,sizeof key);
    NetClient *c=netClientOpen();
    NetResponse response;
    bool stereo=false;
    if(c && post(c,"start",moon?"{\"mode\":\"moonlight\",\"audio\":true}":"{\"mode\":\"steam\",\"audio\":true}",NULL,&response)) {
        json_t *root=json_loadb(response.data,response.size,JSON_REJECT_DUPLICATES,NULL);
        const char *session=json_string_value(json_object_get(root,"session"));
        if(plz_key(session)) {
            snprintf(game.auth,sizeof game.auth,"Bearer %s",session);
            game.connected=true;
            game.avc=json_is_true(json_object_get(root,"h264"));
            game.analog=json_is_true(json_object_get(root,"gamepad"));
            stereo=json_is_true(json_object_get(root,"audio"));
        }
        json_decref(root);netResponseFree(&response);
    }
    if(c)netClientClose(c);
    if(!game.connected) {
        memset(game.auth,0,sizeof game.auth);netExit();
        message="Connection failed. Check the paired host, key and gateway certificate.";return;
    }
    message=NULL;
    for(int i=0;i<(stereo?3:2);i++) {
        if(pthread_create(&game.workers[i],NULL,worker,(void*)(intptr_t)i)) {game.error=true;break;}
        ++game.threads;
    }
}
bool plzGameFrame(uint64_t keys,uint64_t held,PadState *pad) {
    Color text=GFX_RGB(238,244,247),accent=GFX_RGB(91,223,187);
    if(!game.connected) {
        if(libraryOpen){gameLibrary(keys,text,accent);return true;}
        fontDraw(FONT_BOLD,36,76,54,"Game streaming",text);
        fontDraw(FONT_REGULAR,24,76,196,"L   Saved games, favorites and recent games",accent);
        if(keys&HidNpadButton_L){
            gameIndex=gameFilter=0;gameSearch[0]=gameNotice[0]=0;
            readGames();libraryOpen=true;return true;
        }
        fontDraw(FONT_REGULAR,24,76,146,"Direct on LAN    •    A   Moonlight       X   Steam",text);
        fontDraw(FONT_BOLD,27,76,248,"Gateway    •    Y   Moonlight       R   Steam        B   Back",accent);
        if(message)fontDrawClipped(FONT_REGULAR,20,76,394,1120,message,text);
        if(keys&HidNpadButton_B){message=NULL;return false;}
        if(keys&(HidNpadButton_A|HidNpadButton_X))pcLaunch((keys&HidNpadButton_A)!=0,NULL);
        else if(keys&(HidNpadButton_Y|HidNpadButton_R))launch((keys&HidNpadButton_Y)!=0);
        return true;
    }
    if(pcMenu(keys,held,text,accent))return true;
    if(game.error || ((held&HidNpadButton_Plus)&&(held&HidNpadButton_Minus))) {
        message=game.error?"Session ended. Check the connection to your gateway.":"Game closed.";
        plzEndGame();return true;
    }
    const uint64_t map[]={HidNpadButton_B,HidNpadButton_A,HidNpadButton_Y,HidNpadButton_X,
        HidNpadButton_Minus,0,HidNpadButton_Plus,HidNpadButton_StickL,HidNpadButton_StickR,
        HidNpadButton_L,HidNpadButton_R,HidNpadButton_Up,HidNpadButton_Down,HidNpadButton_Left,HidNpadButton_Right};
    unsigned mask=0;
    for(unsigned i=0;i<15;++i)if(map[i]&held)mask|=1u<<i;
    HidAnalogStickState a=padGetStickPos(pad,0),b=padGetStickPos(pad,1);
    char body[160];
    plz_pad(body,mask,game.analog,a.x,-a.y,b.x,-b.y,(held&HidNpadButton_ZL)?32767:0,(held&HidNpadButton_ZR)?32767:0);
    bool submit=false;
    uint32_t ticket=0;
    if(pc.client) {
        for(unsigned seat=0;seat<pc.seats;++seat) {
            PadState *player=seat?&pc.other[seat-1]:pad;
            if(seat)padUpdate(player);
            if(!padIsConnected(player)) {
                plz_direct_detach(pc.client,seat);
                continue;
            }
            uint64_t buttons=padGetButtons(player);
            unsigned bits=0;
            for(unsigned i=0;i<15;++i)if(map[i]&buttons)bits|=1u<<i;
            HidAnalogStickState left=padGetStickPos(player,0),right=padGetStickPos(player,1);
            int16_t axes[]={plz_axis(left.x),plz_axis(-left.y),plz_axis(right.x),plz_axis(-right.y),
                (buttons&HidNpadButton_ZL)?32767:0,(buttons&HidNpadButton_ZR)?32767:0};
            plz_direct_seat(pc.client,seat,bits,axes);
        }
    }
    pthread_mutex_lock(&guard);
    if(!pc.client&&strcmp(body,game.last)) {
        if(game.count==12)game.error=true;
        else {strcpy(game.queue[game.count++],body);strcpy(game.last,body);}
    }
    if(game.ready) {
        if(game.shown)gfxImageChanged(game.shown);
        stbi_image_free(game.shown);
        if(pc.client&&pc.pending){submit=true;ticket=pc.ticket;pc.pending=false;}
        game.shown=game.ready;game.ready=NULL;game.shownW=game.w;game.shownH=game.h;
    }
    pthread_mutex_unlock(&guard);
    if(game.shown) {
        if(pc.client&&pc.played.title[0]) {
            if(readGames()){
                int i=plz_game_find(&games,&pc.played);
                if(i>=0 && !strcmp(games.rows[i].title,pc.played.title)){
                    games.rows[i].opened=(uint64_t)time(NULL);saveGames();
                }
            }
            pc.played.title[0]=0;
        }
        float s=1920.f/game.shownW;
        if(s*game.shownH>1080)s=1080.f/game.shownH;
        float w=s*game.shownW,h=s*game.shownH;
        gfxDrawImageScaledFb((1920-w)/2,(1080-h)/2,w,h,game.shownW,game.shownH,game.shown);
        if(submit)plz_direct_complete(pc.client,ticket,1);
    } else fontDraw(FONT_REGULAR,24,76,150,"Waiting for the host…   + and − to close",text);
    return true;
}
