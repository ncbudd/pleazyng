// SPDX-License-Identifier: GPL-3.0-or-later
// Included inside game.c. One control worker owns pairing and streaming. Only
// the display thread writes selection. The media worker owns its AVCodecContext.
enum { PC_PAIRING, PC_SELECT, PC_STREAM, PC_ENDED };
static struct {
    PlzDirect *client;
    PlzApp apps[256];
    char host[40];
    PlzGame shortcut,played;
    int count,selected,mode;
    bool moon,hevc,pending;
    uint32_t ticket;
    unsigned seats;
    PadState other[3];
    atomic_int phase;
    atomic_bool done;
    uint64_t app;
    const char *note;
} pc;
static void *pcControl(void *arg) {
    (void)arg;
    pc.count=plz_direct_pair(pc.client,pc.apps,256);
    if(pc.count>0&&!game.quit) {
        pc.phase=PC_SELECT;
        while(!game.quit&&pc.phase==PC_SELECT)svcSleepThread(10000000);
        if(!game.quit) {
            int w=pc.mode==2?3840:pc.mode==3?1280:1920;
            int h=pc.mode==2?2160:pc.mode==3?720:1080;
            int result=plz_direct_run(pc.client,pc.app,w,h,pc.mode==2||pc.mode==1?30:60);
            pc.note=result?"Stream ended. Check the PC and game settings.":"Game closed.";
        }
    }else pc.note=pc.count==-2?"Enable Steam Remote Play on the same LAN.":pc.count==-3?
         "The PC has no available apps.":"Pairing failed or expired.";
    pc.phase=PC_ENDED;
    pc.done=true;
    return NULL;
}
static void *pcMedia(void *arg) {
    (void)arg;
    PlzAVC decoder={0};
    char samples[3840];
    while(!game.quit&&!pc.done) {
        if(pc.phase!=PC_STREAM){svcSleepThread(10000000);continue;}
        if(plz_direct_audio(pc.client,samples,sizeof samples))sound(samples,sizeof samples);
        const uint8_t *data=NULL;uint32_t id;
        size_t bytes=plz_direct_video(pc.client,&data,&id);
        if(!bytes){svcSleepThread(2000000);continue;}
        bool accepted=false;
        if(plz_game_decode(&decoder,data,bytes,plz_direct_codec(pc.client))) {
            int w=decoder.latest->width,h=decoder.latest->height;
            uint32_t *image=malloc((size_t)w*h*4);
            if(image) {
                plz_game_pixels(decoder.latest,(uint8_t*)image,0);
                pthread_mutex_lock(&guard);
                bool replaced=pc.pending;
                uint32_t old=pc.ticket;
                stbi_image_free(game.ready);
                game.ready=image;game.w=w;game.h=h;
                pc.ticket=id;pc.pending=true;
                pthread_mutex_unlock(&guard);
                if(replaced)plz_direct_complete(pc.client,old,0);
                accepted=true;
            }
        }
        if(!accepted)plz_direct_complete(pc.client,id,0);
    }
    plz_avc_close(&decoder);
    return NULL;
}
static void pcLaunch(bool moon,const PlzGame *hint) {
    char host[40]={0};
    if(hint){
        if(!plz_direct_address(hint->host)||strlen(hint->host)>=sizeof host){message="Invalid saved address.";return;}
        strcpy(host,hint->host);
    }else if(systemKeyboardInput("PC IPv4 address","",host,sizeof host,15)!=SYSTEM_KEYBOARD_OK)return;
    if(!netInit()){message="Network unavailable.";return;}
    memset(&pc,0,sizeof pc);pc.moon=moon;pc.seats=1;
    padInitialize(&pc.other[0],HidNpadIdType_No2);
    padInitialize(&pc.other[1],HidNpadIdType_No3);
    padInitialize(&pc.other[2],HidNpadIdType_No4);
    strcpy(pc.host,host);if(hint)pc.shortcut=*hint;gameNotice[0]=0;
    pc.client=plz_direct_new(host,moon);
    if(!pc.client){netExit();message="Check the PC address.";return;}
    game.connected=true;message=NULL;
    if(pthread_create(&game.workers[0],NULL,pcControl,NULL)) {
        pc.note="Cannot start game connection.";pc.done=true;return;
    }
    game.threads=1;
    if(!pthread_create(&game.workers[1],NULL,pcMedia,NULL))game.threads=2;
    else {game.quit=true;plz_direct_cancel(pc.client);}
}
static bool pcMenu(uint64_t keys,uint64_t held,Color text,Color accent) {
    if(!pc.client)return false;
    int phase=pc.phase;
    if(pc.done) {
        message=game.quit?"Connection cancelled.":pc.note;
        plzEndGame();return true;
    }
    if((phase!=PC_STREAM&&(keys&HidNpadButton_B))||
       ((held&HidNpadButton_Plus)&&(held&HidNpadButton_Minus))) {
        game.quit=true;plz_direct_cancel(pc.client);
    }
    if(game.quit || phase==PC_ENDED) {
        fontDraw(FONT_REGULAR,24,76,150,"Closing connection…",text);return true;
    }
    if(phase==PC_STREAM)return false;
    fontDraw(FONT_BOLD,36,76,54,pc.moon?"Moonlight":"Steam Remote Play",text);
    if(phase==PC_PAIRING) {
        fontDraw(FONT_REGULAR,24,76,146,pc.moon?"Enter the PIN on your PC if prompted.":
                 "Steam > Settings > Remote Play > Pair Steam Link",text);
        fontDraw(FONT_BOLD,48,76,220,plz_direct_pin(pc.client),accent);
        fontDraw(FONT_REGULAR,21,76,345,"B    Cancel     •     Closing Pleazyng clears the pairing.",text);
        return true;
    }
    if(pc.shortcut.title[0]) {
        if(pc.moon) {
            int found=-1;
            for(int i=0;i<pc.count;i++)if(pc.apps[i].id==pc.shortcut.app &&
                    !strcmp(pc.apps[i].name,pc.shortcut.title))found=i;
            if(found>=0)pc.selected=found;
            else strcpy(gameNotice,"Saved game changed. Select a current app.");
        }else{
            pc.apps[1].id=pc.shortcut.app;strcpy(pc.apps[1].name,pc.shortcut.title);
            pc.count=2;pc.selected=1;
        }
        pc.shortcut.title[0]=0;keys=0;
    }
    if(pc.moon&&(keys&HidNpadButton_Y)&&readGames()) {
        int saved=0;
        for(int i=0;i<pc.count;i++){
            PlzGame g;
            if(!plz_game_make(&g,pc.host,1,pc.apps[i].id,pc.apps[i].name))continue;
            int old=plz_game_find(&games,&g);
            if(old>=0){if(!strcmp(games.rows[old].title,g.title))++saved;}
            else if(plz_game_put(&games,g))++saved;
        }
        if(saveGames())snprintf(gameNotice,sizeof gameNotice,"%d of %d saved. Remove obsolete shortcuts to replace changed IDs.",saved,pc.count);
    }
    if(keys&HidNpadButton_Down)pc.selected=(pc.selected+1)%pc.count;
    if(keys&HidNpadButton_Up)pc.selected=(pc.selected+pc.count-1)%pc.count;
    if(keys&HidNpadButton_X)pc.mode=(pc.mode+1)%4;
    if(keys&HidNpadButton_R)pc.seats=pc.seats%4+1;
    if((keys&HidNpadButton_L)&&plz_game_codec(1))pc.hevc=!pc.hevc;
    const char *modes[]={"1080p60","1080p30","4K30","720p60"};
    fontDraw(FONT_BOLD,25,76,128,modes[pc.mode],accent);
    char controls[160];
    snprintf(controls,sizeof controls,"X   Resolution     L   %s     R   %u controller%s     A   Play     B   Back",
             pc.hevc?"HEVC (CPU)":"H.264",pc.seats,pc.seats>1?"s":"");
    fontDrawClipped(FONT_REGULAR,22,248,128,1320,controls,text);
    fontDrawClipped(FONT_REGULAR,19,76,170,1120,gameNotice[0]?gameNotice:
        (pc.moon?"Y   Save this PC’s apps to your library":"Add Steam games under Saved games with +"),text);
    int start=pc.selected/8*8;
    for(int i=start;i<pc.count&&i<start+8;i++)
        fontDrawClipped(FONT_REGULAR,26,76,215+58*(i-start),1370,pc.apps[i].name,i==pc.selected?accent:text);
    if(keys&HidNpadButton_A){
        if(!plz_direct_configure(pc.client,pc.hevc,pc.seats,2,0)){
            strcpy(gameNotice,"Cannot configure this session.");return true;
        }
        pc.app=pc.apps[pc.selected].id;
        plz_game_make(&pc.played,pc.host,pc.moon,pc.app,pc.apps[pc.selected].name);
        pc.phase=PC_STREAM;
    }
    return true;
}
