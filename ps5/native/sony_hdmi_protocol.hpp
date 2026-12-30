// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <cstddef>
#include <cstdint>

// Names for the GameOS HDMI bridge program format used by the PS5 kernel
// transport. This is an application-side description of captured protocol
// facts; it does not grant access to the Sony ICC service.
namespace plzdv::sony_hdmi {
constexpr uint8_t kIccHdmiService=0x10;
constexpr uint16_t kIccHdmiI2cExec=0x0000;
constexpr size_t kProgramOffset=16;
constexpr uint8_t kOperationHeaderBytes=4;

constexpr uint8_t kGroupRead=1;
constexpr uint8_t kGroupRegister=2;
constexpr uint8_t kGroupWait=3;

constexpr uint8_t kOpRead=1;
constexpr uint8_t kOpWriteBlock=1;
constexpr uint8_t kOpWrite=2;
constexpr uint8_t kOpMask=3;
constexpr uint8_t kOpDelayMs=1;
constexpr uint8_t kOpWaitSet=2;
constexpr uint8_t kOpWaitClear=3;

// FLAVA3 register addresses decoded from GameOS.
constexpr uint16_t kFlavaPacketEnable=0x7203;
constexpr uint16_t kFlavaPacketSend=0x7204;
constexpr uint16_t kFlavaAvi=0x7225;
constexpr uint16_t kFlavaAviFlags=0x7226;
constexpr uint16_t kFlavaAviContentType=0x7228;
constexpr uint16_t kFlavaVrrPacket=0x7214;
// GameOS uses this bank for its Forum VSIF; the Linux Dolby carrier writes
// the Dolby payload here with its separate packet-enable bit.
constexpr uint16_t kFlavaVendorPacketBank=0x72c0;

// GameOS-defined InfoFrame enable bits, plus the Dolby slot bit used by the
// independently tested PS5 Linux carrier. They are distinct on this bank.
constexpr uint8_t kPacketDolbyVendor=0x04;
constexpr uint8_t kPacketDrm=0x01;
constexpr uint8_t kPacketAvi=0x40;
constexpr uint8_t kPacketForumVsif=0x80;
}
