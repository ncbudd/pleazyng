// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <switch.h>
#include "player.h"
#include "soak.h"
extern PlzSoak plzSoak;
void plzMeasure(Player *p,uint64_t now,unsigned seeks,bool converted,bool neural);
void plzLeaveWatch(void);
bool plzWatchInput(Player *p,bool allowed,uint64_t down,uint64_t held,uint64_t now);
void plzWatchTick(Player *p,uint64_t now,bool controls);
void plzWatchDraw(uint64_t now);
void plzResetChord(void);
void plzShelf(void);
void plzGames(void);
void plzPodcasts(void);
void plzAudioLibrary(void);
bool plzAudioFrame(uint64_t keys);
void plzAudioExit(void);
void plzRecord(void);
void plzInitRecorder(void);
bool plzRecorder(uint64_t keys);
void plzFinishRecording(void);
bool plzOverlay(uint64_t keys,uint64_t held,PadState *pad);
bool plzGameFrame(uint64_t keys,uint64_t held,PadState *pad);
void plzEndGame(void);
void plzExit(void);
void plzReportPanes(Player *player);
void plzClosePanes(void);
uint64_t plzPaneButtons(Player *player,uint64_t pressed,uint64_t down,uint64_t held,uint64_t now);
bool plzGrid(Player *player,const GfxVideoFrame *primary,uint64_t now);
void plzSetMotion(bool enabled);
