// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/stream_shortcuts.hpp"
#include <cassert>

int main(){
    using namespace evo::PadButtons;
    using Route=plz::StreamShortcuts::Route;
    for(bool direct:{true,false})for(bool multi:{true,false})for(bool touchFirst:{true,false}){
        plz::StreamShortcuts state;
        uint32_t keys,pressed;
        int lt,rt;
        auto tick=[&](uint32_t input,int left=0,int right=0){
            keys=input;lt=left;rt=right;
            return state.route(keys,lt,rt,direct,multi,pressed);
        };
        const uint32_t stick=multi?R3:L3;
        const uint32_t chord=TouchPad|stick;
        const uint32_t remaining=touchFirst?stick:TouchPad;
        assert(tick(chord)==Route::Neutral && state.suspended);
        assert(tick(chord)==Route::Neutral && state.suspended);
        assert(tick(remaining)==Route::Neutral);
        assert(tick(chord)==Route::Neutral && state.suspended);
        assert(tick(Cross)==Route::Neutral);
        assert(tick(chord|Cross)==Route::Neutral && !state.suspended);
        assert(tick(remaining|Cross)==Route::Neutral);
        assert(tick(Cross|Square)==Route::Forward && keys==Square);
        assert(tick(0)==Route::Forward);
        assert(tick(Cross)==Route::Forward && keys==Cross);
        if(multi){
            assert(tick(TouchPad|L3)==Route::Layout && (pressed&L3) && !state.suspended);
            assert(tick(TouchPad|L3)==Route::Layout && !pressed);
            assert(tick(TouchPad|L1|Right|R2,30,220)==Route::Layout);
            assert(tick(L1|Right|R2|Circle,20,210)==Route::Forward && keys==Circle && !lt && !rt);
            assert(tick(Right,0,12)==Route::Forward && !keys && !rt);
            assert(tick(0,100,0)==Route::Forward && lt==100);
            assert(tick(R2|Right,0,200)==Route::Forward && keys==(R2|Right) && rt==200);
        }else{
            assert(tick(TouchPad)==(direct?Route::Forward:Route::Layout));
        }
        assert(tick(chord)==Route::Neutral && state.suspended);
        assert(tick(TouchPad|Options)==Route::Close);
    }
}
