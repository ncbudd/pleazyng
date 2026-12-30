// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <winrt/Windows.Data.Json.h>
#include <string>
namespace dvr {
using namespace winrt;
using namespace Windows::Data::Json;
inline bool validId(std::wstring const& value) {
    return !value.empty() && value.size()<=120 &&
           value.find_first_not_of(L"0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_-")==std::wstring::npos;
}
inline bool matches(JsonObject const& plan,std::wstring const& program,std::wstring const& channel) {
    if(!plan||!validId(program)||!validId(channel))return false;
    return std::wstring(plan.GetNamedString(L"ProgramId",L""))==program &&
           std::wstring(plan.GetNamedString(L"ChannelId",L""))==channel &&
           !plan.GetNamedString(L"StartDate",L"").empty() &&
           !plan.GetNamedString(L"EndDate",L"").empty();
}
}
