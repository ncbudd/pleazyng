// SPDX-License-Identifier: GPL-3.0-or-later
#include "app.h"
#include "extras.h"
#include "font.h"
#include "keyboard_system.h"
#include "net.h"
#include "party_port.h"
#include <stdio.h>
#include <string.h>

static bool choosing,online,wasPaused;
static int oldSpeed;
static uint64_t showUntil;
static char hint[192];
static void note(const char *text,uint64_t now) {
    snprintf(hint,sizeof hint,"%s",text);showUntil=now+6000000000ULL;
}
void plzLeaveWatch(void) {
    if(online){plz_party_end();netExit();}
    choosing=online=false;showUntil=0;
}
static void detach(Player *p,uint64_t now,bool failed) {
    plzLeaveWatch();
    playerSetSpeed(p,oldSpeed,now);
    if(playerPaused(p)!=(failed||wasPaused))playerTogglePause(p,now);
}
static void join(Player *p,const char *choice) {
    char name[128],title[512],code[40];
    bool valid=choice!=NULL;
    if(!valid&&systemKeyboardInput("Six-character room code","",code,sizeof code,12)==SYSTEM_KEYBOARD_OK)choice=code;
    valid=choice&&systemKeyboardInput("Public display name","",name,sizeof name,32)==SYSTEM_KEYBOARD_OK&&
        systemKeyboardInput("Shared title (must match all viewers)","",title,sizeof title,120)==SYSTEM_KEYBOARD_OK;
    uint64_t now=armTicksToNs(armGetSystemTick());
    if(valid&&netInit()) {
        if(plz_party_begin(name,choice,title,playerDuration(p)/1000000)) {
            choosing=false;online=true;note("Connecting to Watch Together…",now);return;
        }
        netExit();
    }
    detach(p,now,false);note("Room not opened. Check the name, code and title.",now);
}
bool plzWatchInput(Player *p,bool allowed,uint64_t down,uint64_t held,uint64_t now) {
    if(choosing) {
        if(down&HidNpadButton_B)detach(p,now,false);
        else if(down&HidNpadButton_A)join(p,"na");
        else if(down&HidNpadButton_X)join(p,"eu");
        else if(down&HidNpadButton_Y)join(p,"asia");
        else if(down&HidNpadButton_R)join(p,NULL);
        return true;
    }
    if(!(held&HidNpadButton_ZL)||!(down&HidNpadButton_Y))return false;
    if(online){detach(p,now,false);note("Left Watch Together",now);return true;}
    if(!allowed||playerDuration(p)<=0){note("Open a seekable video first.",now);return true;}
    choosing=true;wasPaused=playerPaused(p);oldSpeed=playerSpeed(p);
    if(!wasPaused)playerTogglePause(p,now);
    return true;
}
void plzWatchTick(Player *p,uint64_t now,bool controls) {
    if(!online)return;
    PlzPartyFrame frame={.duration=playerDuration(p)/1000000,.position=playerPosition(p)/1000000,
        .paused=playerPaused(p),.speed=playerSpeed(p),.loading=playerWaitingForPicture(p)};
    if(!plz_party_tick(&frame)){
        detach(p,now,true);note(frame.note[0]?frame.note:"Room closed",now);return;
    }
    if(controls||strcmp(hint,frame.note))note(frame.note,now);
    if(frame.seek>=0)playerSeekTo(p,frame.seek*1000000,now);
    if(frame.speed!=playerSpeed(p))playerSetSpeed(p,frame.speed,now);
    if(frame.paused!=playerPaused(p))playerTogglePause(p,now);
}
void plzWatchDraw(uint64_t now) {
    if(choosing) {
        gfxFillRoundRect(64,170,1152,355,24,GFX_RGB(12,17,23));
        fontDraw(FONT_BOLD,32,98,199,"Watch Together",GFX_RGB(107,230,199));
        fontDraw(FONT_REGULAR,22,98,266,"Each viewer opens their own copy. The public relay receives your display name,",GFX_RGB(233,238,244));
        fontDraw(FONT_REGULAR,22,98,305,"playback state and, when hosting, the title you enter and its duration.",GFX_RGB(233,238,244));
        fontDraw(FONT_REGULAR,23,98,383,"Host     A  North America       X  Europe       Y  Asia",GFX_RGB(107,230,199));
        fontDraw(FONT_REGULAR,23,98,446,"R  Join with a code          B  Back          ZL + Y  Leave during playback",GFX_RGB(233,238,244));
    } else if(now<showUntil) {
        gfxFillRoundRect(60,37,1160,50,14,GFX_RGB(12,17,23));
        fontDrawClipped(FONT_REGULAR,21,78,46,1115,hint,GFX_RGB(107,230,199));
    }
}
