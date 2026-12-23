// SPDX-License-Identifier: GPL-3.0-or-later
// Reuse Steam-Link-PS5's ihslib HID reports. Pleazyng already owns the pad
// and reserves Touchpad combinations locally, so do not open it a second time.
#include "direct.hpp"
#include <cstring>
#include <chrono>
#define sceUserServiceInitialize plzUsers
#define sceUserServiceGetLoginUserIdList plzUserList
#define scePadInit plzInitPad
#define scePadOpen plzOpenPad
#define scePadClose plzClosePad
#define scePadReadState plzReadPad
#define scePadSetVibration plzRumble
#define scePadSetVibrationMode plzRumbleMode
#define scePadSetLightBar plzLight
#define scePadResetLightBar plzResetLight
#define scePadSetMotionSensorState plzMotion
#include "hid_ps5.cpp"

namespace {
std::mutex reading;
plz::PcStream::Pad report;
}
void plzSteamInput(plz::PcStream::Pad state){
    std::lock_guard<std::mutex> guard(reading);
    report=state;
}
namespace slp {
void log(const char*,...){}
}
extern "C" {
int plzUsers(const void*){return 0;}
int plzUserList(int *users){users[0]=1;users[1]=users[2]=users[3]=-1;return 0;}
int plzInitPad(){return 0;}
int plzOpenPad(int user,int,int,const void*){return user==1?1:-1;}
int plzClosePad(int){return 0;}
int plzReadPad(int id,void *sample){
    if(!sample || id!=1)return -1;
    std::lock_guard<std::mutex> guard(reading);
    slp::hid::PadSample p{};
    p.buttons=report.keys;
    p.left_x=report.lx;p.left_y=report.ly;p.right_x=report.rx;p.right_y=report.ry;
    p.left_trigger=report.lt;p.right_trigger=report.rt;
    p.connected=1;p.connected_count=1;
    p.timestamp_us=std::chrono::duration_cast<std::chrono::microseconds>(
        std::chrono::steady_clock::now().time_since_epoch()).count();
    std::memcpy(sample,&p,sizeof(p));return 0;
}
// Only transport inputs owned by the player. Do not claim support for
// device outputs or inertial sensors on this virtual controller.
int plzRumble(int,const void*){return -1;}
int plzRumbleMode(int,int){return -1;}
int plzLight(int,const void*){return -1;}
int plzResetLight(int){return -1;}
int plzMotion(int,bool){return -1;}
}
