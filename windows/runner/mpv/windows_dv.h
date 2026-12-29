// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <windows.h>

#include <string>

namespace mpv::windv {
void Register(HWND host, bool enabled);
void Unregister(HWND host);
void Enable(HWND host, bool enabled);
void Reset(HWND host);
std::string Status(HWND host);
std::string Reference(HWND host);
}  // namespace mpv::windv
