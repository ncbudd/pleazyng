// SPDX-License-Identifier: GPL-3.0-or-later
// Inside game.c, UI thread only. Opening a saved game still pairs the host.
#include "game_shelf.h"
#include "approot.h"
#include <time.h>
static PlzShelf games;
static char gameFile[640],gameSearch[96],gameNotice[160];
static bool libraryOpen,gameRead;
static int gameIndex,gameFilter,gameOrder[PLZ_GAMES],gameCount;
static void pcLaunch(bool moon,const PlzGame *hint);
static void refreshGames(void) {
    gameCount=plz_game_list(&games,gameOrder,gameFilter,gameSearch);
    if(gameIndex>=gameCount)gameIndex=gameCount?gameCount-1:0;
}
static bool readGames(void) {
    appConfigPath(gameFile,sizeof gameFile,"games.txt");
    gameRead=plz_shelf_load(&games,gameFile)!=0;
    if(!gameRead)strcpy(gameNotice,"Cannot read games.txt. Your original list has been preserved.");
    refreshGames();
    return gameRead;
}
static bool saveGames(void) {
    if(!gameRead || !plz_shelf_save(&games,gameFile)) {
        readGames();strcpy(gameNotice,"Cannot save the library. Check the SD card.");return false;
    }
    refreshGames();return true;
}
static void addSteamTitle(void) {
    char host[40]={0},id[32]={0},name[256]={0};
    uint64_t app=0;PlzGame entry;
    if(!gameRead)return;
    if(systemKeyboardInput("PC IPv4 address","",host,sizeof host,15)!=SYSTEM_KEYBOARD_OK ||
       systemKeyboardInput("Numeric Steam game ID","",id,sizeof id,10)!=SYSTEM_KEYBOARD_OK ||
       systemKeyboardInput("Game title","",name,sizeof name,80)!=SYSTEM_KEYBOARD_OK)return;
    if(!plz_direct_address(host)||!plz_game_number(id,&app)||!app||app>UINT32_MAX||
       !plz_game_make(&entry,host,0,app,name)) {
        strcpy(gameNotice,"Check the PC address, Steam app ID and title.");return;
    }
    int i=plz_game_find(&games,&entry);
    if(i>=0){entry.favorite=games.rows[i].favorite;entry.opened=games.rows[i].opened;}
    if(!plz_game_put(&games,entry)){strcpy(gameNotice,"Library full. Remove a shortcut first.");return;}
    gameFilter=gameIndex=0;gameSearch[0]=0;
    if(saveGames())strcpy(gameNotice,"Steam game saved.");
}
static void gameLibrary(uint64_t keys,Color text,Color accent) {
    if(keys&HidNpadButton_B){libraryOpen=false;message=NULL;return;}
    if(keys&HidNpadButton_Plus)addSteamTitle();
    if(keys&HidNpadButton_Y){gameFilter=(gameFilter+1)%3;gameIndex=0;refreshGames();}
    if(keys&HidNpadButton_R) {
        char query[96]={0};
        if(systemKeyboardInput("Title or PC address","",query,sizeof query,30)==SYSTEM_KEYBOARD_OK){
            strcpy(gameSearch,query);gameIndex=0;refreshGames();
        }
    }
    if(keys&HidNpadButton_L){gameSearch[0]=0;gameIndex=gameFilter=0;refreshGames();}
    if(gameCount) {
        if(keys&HidNpadButton_Up)gameIndex=(gameIndex+gameCount-1)%gameCount;
        if(keys&HidNpadButton_Down)gameIndex=(gameIndex+1)%gameCount;
        if(keys&HidNpadButton_Left)gameIndex=gameIndex>=8?gameIndex-8:0;
        if(keys&HidNpadButton_Right)gameIndex=gameIndex+8<gameCount?gameIndex+8:gameCount-1;
        int i=gameOrder[gameIndex];
        if(keys&HidNpadButton_A) {
            PlzGame item=games.rows[i];
            libraryOpen=false;pcLaunch(item.moon!=0,&item);return;
        }
        if(keys&HidNpadButton_X){games.rows[i].favorite^=1;gameNotice[0]=0;saveGames();}
        else if(keys&HidNpadButton_Minus){
            plz_game_remove(&games,i);
            if(saveGames())strcpy(gameNotice,"Shortcut removed.");
        }
    }
    char line[480];
    snprintf(line,sizeof line,"%s   •   %d   %s",gameFilter==1?"Favorites":gameFilter==2?"Recent games":"Saved games",
             gameCount,gameSearch);
    fontDrawClipped(FONT_BOLD,32,76,50,1120,line,text);
    fontDraw(FONT_REGULAR,20,76,108,"A  Connect     X  Favorite     Y  Filter     R  Search     L  Reset     +  Add Steam     −  Remove     B  Back",accent);
    if(!gameCount)fontDraw(FONT_REGULAR,22,76,210,"Connect to Moonlight to save its apps, or press + to add a Steam game.",text);
    for(int start=gameIndex/8*8,j=start;j<gameCount&&j<start+8;j++){
        const PlzGame *g=&games.rows[gameOrder[j]];
        snprintf(line,sizeof line,"%s%s    •    %s    •    %s",g->favorite?"★  ":"",g->title,g->moon?"Moonlight":"Steam",g->host);
        fontDrawClipped(FONT_REGULAR,23,76,164+(j-start)*55,1120,line,j==gameIndex?accent:text);
    }
    if(gameNotice[0])fontDrawClipped(FONT_REGULAR,20,76,635,1120,gameNotice,text);
}
