// SPDX-License-Identifier: GPL-3.0-or-later
// Xbox Developer Mode media capability probe. On a console this queries
// ProtectionCapabilities.IsTypeSupported for the measured HEVC/HDR10 feature
// strings and reports the live result; on a host build it prints the
// expected plan from the shared model.
#include "xbox_probe.h"
#include <cstdio>

#if defined(_WIN32)
#include <windows.h>
#include <Windows.Protection.h>
#include <wrl/client.h>
#include <wchar.h>
#include <string>

using namespace ABI::Windows::Media::Protection;
using namespace Microsoft::WRL;

static bool querySupported(const std::string& feature){
    ComPtr<IProtectionCapabilities> caps;
    if(FAILED(GetActivationFactory(HStringReference(
        RuntimeClass_Windows_Media_Protection_ProtectionCapabilities).Get(),
        &caps)))return false;
    const int wideLen=MultiByteToWideChar(CP_UTF8,0,feature.c_str(),-1,nullptr,0);
    if(wideLen<=0)return false;
    std::wstring wide(static_cast<size_t>(wideLen),L'\0');
    MultiByteToWideChar(CP_UTF8,0,feature.c_str(),-1,wide.data(),wideLen);
    HSTRING key=nullptr;
    if(FAILED(WindowsCreateString(wide.c_str(),static_cast<UINT32>(wide.size()-1),
                                  &key)))return false;
    boolean supported=false;
    HRESULT hr=caps->IsTypeSupported(key,HStringReference(
        L"com.microsoft.playready.hardware").Get(),&supported);
    WindowsDeleteString(key);
    return SUCCEEDED(hr) && supported!=FALSE;
}
#endif

int main(){
    using namespace plz::console;
    namespace probe=plz::console::xboxprobe;
    const bool declared=true;
    std::printf("xbox probe: memory budget %u MiB (hevcPlayback=%s)\n",
                probe::memoryBudget(declared),declared?"declared":"absent");
    for(const auto& q:probe::probePlan()){
        auto feature=XboxMedia::playreadyFeature(q.codec,q.dims,q.hdr,
                                                 q.display,q.displayBpc);
        bool want=probe::expected(q);
        std::printf("  %-4s %ux%u@%u %s %s: expected=%s feature=%s\n",
                    codecName(q.codec),q.dims.width,q.dims.height,q.dims.fps,
                    q.hdr?"hdr":"sdr",q.display?"4kdisplay":"-",
                    want?"yes":"no",feature.c_str());
    }
#if defined(_WIN32)
    for(const auto& q:probe::probePlan()){
        auto feature=XboxMedia::playreadyFeature(q.codec,q.dims,q.hdr,
                                                 q.display,q.displayBpc);
        bool live=querySupported(feature);
        std::printf("  live IsTypeSupported=%s\n",live?"yes":"no");
    }
#endif
    return 0;
}
