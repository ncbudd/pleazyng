// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <algorithm>
#include <array>

namespace plz {
// Match NgSetPlayback. The controller and PlayerScreen process input and
// segment markers on the application thread. Never read a Hub from a decoder.
struct PlaybackSteps {
    static constexpr std::array<int,9> seconds={5,10,15,20,30,45,60,90,120};
    int forward=30,backward=10,intro=-1; // -1 follows the original combined player preference
    static bool allowed(int n){return std::find(seconds.begin(),seconds.end(),n)!=seconds.end();}
    int delta(bool right)const{return right?forward:-backward;}
    int segment(bool isIntro,int playerMode)const{return isIntro && intro!=-1?intro:playerMode;}
};
inline PlaybackSteps activeSteps;
}
