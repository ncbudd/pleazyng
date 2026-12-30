// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <switch.h>
#include "player.h"
void plzShelf(void);
void plzGames(void);
bool plzOverlay(uint64_t keys,uint64_t held,PadState *pad);
bool plzGameFrame(uint64_t keys,uint64_t held,PadState *pad);
void plzEndGame(void);
void plzExit(void);
void plzClosePanes(void);
bool plzPaneInput(uint64_t down,uint64_t held,uint64_t now);
bool plzGrid(Player *player,const GfxVideoFrame *primary,uint64_t now);
void plzSetMotion(bool enabled);
