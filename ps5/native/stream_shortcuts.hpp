// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "evo/Common.hpp"

namespace plz {
// Resolve system shortcuts on the physical pad, before game remapping. A
// control used locally belongs to the console until it is fully released.
struct StreamShortcuts {
    enum class Route { Forward, Layout, Neutral, Close };
    uint32_t lastButtons=0,localHeld=0;
    bool suspended=false,consumeChord=false;

    Route route(uint32_t& keys,int& lt,int& rt,bool direct,bool alongside,uint32_t& pressed){
        using namespace evo::PadButtons;
        pressed=keys & ~lastButtons;
        lastButtons=keys;
        if((keys&TouchPad) && (keys&Options))return Route::Close;

        // In multiview L3 belongs to the floating-pane editor.
        const uint32_t chord=TouchPad|(alongside?R3:L3);
        if(!(keys&chord))consumeChord=false;
        if((keys&chord)==chord && (pressed&chord) && !consumeChord){
            suspended=!suspended;
            consumeChord=true;
        }
        const bool layer=(keys&TouchPad) && (!direct || alongside);
        const uint32_t held=keys|(lt?L2:0)|(rt?R2:0);
        localHeld&=held;
        if(suspended || consumeChord || layer){
            localHeld|=held & ~TouchPad;
            return suspended || consumeChord?Route::Neutral:Route::Layout;
        }
        keys&=~localHeld;
        if(localHeld&L2)lt=0;
        if(localHeld&R2)rt=0;
        return Route::Forward;
    }
};
} // namespace plz
