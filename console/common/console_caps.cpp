// SPDX-License-Identifier: GPL-3.0-or-later
#include "console_caps.hpp"

namespace plz::console {

std::string XboxMedia::playreadyFeature(Codec c, const Dimensions& d, bool hdr,
                                        bool display, uint32_t displayBpc){
    const char* codecs=nullptr;
    switch(c){
        case Codec::H264:codecs="avc1.64002a,mp4a";break;
        case Codec::Hevc:codecs="hvc1,mp4a";break;
        case Codec::Vp9:codecs="vp09.02.51.10.01.09.16.09.00,mp4a";break;
        default:return {};
    }
    std::string s="video/mp4;codecs=\"";
    s+=codecs;
    s+="\";features=\"decode-res-x="+std::to_string(d.width);
    s+=",decode-res-y="+std::to_string(d.height);
    s+=",decode-bitrate=20000,decode-fps="+std::to_string(d.fps);
    s+=(c==Codec::H264?",decode-bpc=8":",decode-bpc=10");
    if(display){
        s+=",display-res-x="+std::to_string(d.width);
        s+=",display-res-y="+std::to_string(d.height);
        s+=",display-bpc="+std::to_string(displayBpc);
    }
    if(hdr)s+=",hdr=1";
    s+="\"";
    return s;
}

} // namespace plz::console
