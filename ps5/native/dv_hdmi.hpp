// SPDX-License-Identifier: GPL-3.0-or-later
// Standard (TV-led) Dolby Vision over a byte-exact full-range RGB8 tunnel.
// CTA-861 extension blocks, AVI v2 and Dolby OUI 00-D0-46 VSIF v1.
// Protocol references: LibreELEC-Hades Linux patches 9900, 9910, 9959.
#pragma once
#include <algorithm>
#include <array>
#include <cstdint>
#include <cstddef>
#include <optional>
#include <vector>

namespace plzdv {
enum class SinkStatus { Unknown, Invalid, NoDolby, Legacy, LowLatencyOnly, NoFullRange, Standard };
// Only rates with a measured Prospero refresh token and an exact UHD VIC.
// 25 Hz (VIC 94) is valid in a packet, but has no confirmed VideoOut token.
inline bool videoOutUhd(unsigned vic){
    return vic==93 || vic==95 || vic==96 || vic==97;
}
struct Sink {
    SinkStatus status=SinkStatus::Unknown;
    std::array<bool,128> modes{};
    bool uhd60=false;
    // Compare the validated, normalized EDID in memory only. Two TVs
    // can advertise identical timings but need separate metadata history.
    std::vector<uint8_t> edid{};
    bool allm=false;
    unsigned dmVersion=0;
    // Only DM4+ reads the content-mapping v4 extension levels. A
    // version-zero Dolby block carries the decimal version separately.
    bool acceptsCm4()const{return dmVersion>=4;}
    // The legacy carrier needs its own packet pair. Do not admit it to
    // a route that only knows the 27-byte Dolby OUI or an external injector.
    bool legacy()const{return status==SinkStatus::Legacy;}
    bool allowsController(unsigned vic)const{
        return allows(vic) || (legacy() && !edid.empty() && videoOutUhd(vic) &&
                               (vic<96 || uhd60) && modes[vic]);
    }
    bool allows(unsigned vic)const{
        return status==SinkStatus::Standard && vic<modes.size() && modes[vic] &&
               (uhd60 || (vic!=96 && vic!=97));
    }
};
// A selection affects only the in-memory rehearsal. Keep both resolutions
// together so the next decoded picture determines the actual VIC.
inline unsigned nominalHz(unsigned vic){
    switch(vic){
        case 32: case 93:return 24;
        case 33: case 94:return 25;
        case 34: case 95:return 30;
        case 31: case 96:return 50;
        case 16: case 97:return 60;
        default:return 0;
    }
}
inline std::vector<unsigned> probeRates(const Sink& sink){
    std::vector<unsigned> rates{0};
    for(unsigned vic=93;vic<=97;vic++){
        constexpr unsigned hd[]={32,33,34,31,16};
        if(sink.allows(vic) || sink.allows(hd[vic-93]))rates.push_back(nominalHz(vic));
    }
    return rates;
}
void requestProbe(const Sink& connected,unsigned hz=0,std::optional<unsigned> activeVic={});
// A candidate can be compared with a link analyzer only while the original
// normalized live EDID still matches the packed probe.
struct ProbeReference {
    uint32_t rgbCrc;
    int64_t pts;
    unsigned vic;
};
std::optional<ProbeReference> probeReference(const Sink& connected);
inline uint8_t checksum(const uint8_t* data,size_t size){
    unsigned sum=0;
    for(size_t i=0;i<size;i++)sum+=data[i];
    return uint8_t(0u-sum);
}
inline Sink parseEdid(const uint8_t* data,size_t bytes){
    if(!bytes)return {};
    constexpr uint8_t magic[]={0,255,255,255,255,255,255,0};
    const Sink bad{SinkStatus::Invalid};
    if(!data || bytes<128 || bytes%128 || !std::equal(magic,magic+8,data) ||
       size_t(data[126])+1!=bytes/128)return bad;
    Sink sink{SinkStatus::NoDolby};
    bool qs=false,vcdb=false,found=false,forum=false;
    for(size_t i=0;i<bytes;i+=128){
        auto block=data+i;
        if(checksum(block,128))return bad;
        if(!i || block[0]!=2 || block[1]<3 || !block[2])continue;
        unsigned end=block[2];
        if(end<4 || end>127)return bad;
        for(unsigned pos=4;pos<end;){
            unsigned header=block[pos++],tag=header>>5,len=header&31;
            if(pos+len>end)return bad;
            auto p=block+pos;
            pos+=len;
            if(tag==2)for(unsigned j=0;j<len;j++){
                // Only 1..64 have the native-bit alias. Do not infer
                // full RGB timing support from a YCbCr 4:2:0-only block.
                unsigned vic=p[j];
                if(vic>=129 && vic<=192)vic-=128;
                if(vic && vic<128)sink.modes[vic]=true;
            }
            // HF-VSDB / HF-SCDB, bit 1 at +8 including the block header.
            if((tag==3 && len>=3 && p[0]==0xd8 && p[1]==0x5d && p[2]==0xc4) ||
               (tag==7 && len && p[0]==0x79)){
                sink.allm=!forum && len>=8 && (p[7]&2);
                forum=true; // ambiguous duplicates cannot authorize the test
            }
            if(tag!=7)continue;
            if(!len)return bad;
            if(p[0]==0){
                if(vcdb || len!=2)return bad;
                vcdb=true;qs=(p[1]&64)!=0;
            }
            if(p[0]!=1)continue;
            if(len<4)return bad;
            if(p[1]!=0x46 || p[2]!=0xd0 || p[3])continue;
            if(found || len<11)return bad;
            found=true;
            sink.dmVersion=2+((p[4]>>2)&7);
            switch(p[4]>>5){
            case 2:
                sink.status=(p[6]&3)>=2?SinkStatus::Standard:SinkStatus::LowLatencyOnly;
                sink.uhd60=true;
                break;
            case 1:
                if(len!=11 && len!=14)return bad;
                if(len==11 && (p[7]&3)>1)return bad;
                sink.status=len==11 && (p[7]&3)==1?SinkStatus::Standard:SinkStatus::Legacy;
                sink.uhd60=(p[4]&2)!=0;
                break;
            case 0:
                if(len!=25)return bad;
                sink.dmVersion=p[20]>>4;
                sink.status=SinkStatus::Legacy;
                sink.uhd60=(p[4]&2)!=0;
                break;
            default:return bad;
            }
        }
    }
    if(sink.status==SinkStatus::Standard || sink.legacy()){
        if(!qs)sink.status=SinkStatus::NoFullRange;
        else sink.edid.assign(data,data+bytes);
    }
    return sink;
}

// VideoOut prefixes the EDID with a block count. Ignore only bytes after
// those blocks. The base header, extension count and checksums still apply.
using VideoOutEdid=std::array<uint8_t,512>;
inline size_t normalizeVideoOutEdid(const uint8_t* reply,size_t bytes,VideoOutEdid& normalized){
    if(!reply || !bytes || !reply[0] || reply[0]>4 || size_t(reply[0])*128>bytes-1)return 0;
    const size_t length=size_t(reply[0])*128;
    const uint8_t *edid=reply+1;
    if(size_t(edid[126])+1!=reply[0])return 0;
    // VideoOut has returned 09 FF FF FF FF FF FF 00. Only repair this
    // transport quirk. The base checksum must include the original 09.
    // The parser or exact match below validates all remaining bytes.
    if(edid[0]!=0 && (edid[0]!=9 || checksum(edid,128)))return 0;
    std::copy_n(edid,length,normalized.begin());
    normalized[0]=0;
    normalized[127]=uint8_t(normalized[127]+edid[0]);
    return length;
}
inline Sink parseVideoOutEdid(const uint8_t* reply,size_t bytes){
    VideoOutEdid normalized;
    const auto length=normalizeVideoOutEdid(reply,bytes,normalized);
    if(!length)return {SinkStatus::Invalid};
    return parseEdid(normalized.data(),length);
}

// Use only with the validated EDID pinned at arm time. Full byte equality
// covers all checksums, extensions and receiver identity without allocating
// or walking the CTA blocks twice per video refresh.
inline bool sameVideoOutEdid(const uint8_t* reply,size_t bytes,const Sink& pinned){
    VideoOutEdid normalized;
    const auto length=normalizeVideoOutEdid(reply,bytes,normalized);
    return length && length==pinned.edid.size() &&
           std::equal(pinned.edid.begin(),pinned.edid.end(),normalized.begin());
}

// HDMI data island, before sync insertion and TERC4 coding. Each pixel
// clock carries one header bit and two bits from each of four subpackets.
// See HDMI 1.4b figures 5-4 and 5-5 and hdl-util/hdmi packet_assembler.
using Island=std::array<uint16_t,32>;
inline uint8_t parityByte(const uint8_t *p,size_t n){
    uint8_t state=0;
    for(size_t i=0;i<n;i++){
        state^=p[i];
        for(int b=0;b<8;b++)state=(state>>1)^((state&1)?0x83:0);
    }
    return state;
}
template<size_t N> inline Island encodeIsland(const std::array<uint8_t,N>& frame){
    static_assert(N>=4 && N<=31);
    std::array<uint8_t,4> header{frame[0],frame[1],frame[2],parityByte(frame.data(),3)};
    std::array<std::array<uint8_t,8>,4> body{};
    for(size_t i=0;i<N-3;i++)body[i/7][i%7]=frame[i+3];
    for(auto& block:body)block[7]=parityByte(block.data(),7);
    Island result{};
    for(unsigned i=0;i<32;i++){
        result[i]=(header[i/8]>>(i%8))&1;
        for(unsigned j=0;j<4;j++){
            unsigned pair=body[j][i/4]>>(2*(i%4));
            result[i]|=((pair&1)<<(1+j))|(((pair>>1)&1)<<(5+j));
        }
    }
    return result;
}

// Channel symbols during the data island only. The timing generator owns
// sync, preamble and guard bands. The reference starts with AVI, then VSIF.
using Terc4=std::array<std::array<uint16_t,3>,32>;
inline Terc4 encodeTerc4(const Island& words,bool first,uint8_t sync=0){
    constexpr uint16_t code[]={0x29c,0x263,0x2e4,0x2e2,0x171,0x11e,0x18e,0x13c,
                               0x2cc,0x139,0x19c,0x2c6,0x28e,0x271,0x163,0x2c3};
    Terc4 clocks{};
    for(size_t i=0;i<words.size();++i){
        unsigned word=words[i];
        unsigned blue=((i||!first)?8:0)|((word&1)<<2)|(sync&3);
        clocks[i]={code[blue],code[(word>>1)&15],code[(word>>5)&15]};
    }
    return clocks;
}

// A driver must apply both frames with the corresponding unmodified raster,
// no static HDR InfoFrame, dithering, UI composition or colour conversion.
struct HdmiFrames {
    std::array<uint8_t,31> vendor{0x81,1,27,0,0x46,0xd0,0,2};
    std::array<uint8_t,17> avi{0x82,2,13,0,0,0x20,8};
    explicit HdmiFrames(uint8_t vic){
        avi[7]=vic;
        avi[3]=checksum(avi.data(),avi.size());
        vendor[3]=checksum(vendor.data(),vendor.size());
    }
    // HDMI 1.4b uses a 24-byte HDMI VSIF payload. Clear the three
    // unused bytes in the FLAVA3 bank when replacing a longer packet.
    static HdmiFrames hdmi14(uint8_t vic){
        HdmiFrames f(vic);
        f.vendor={0x81,1,24,0,3,0x0c,0};
        if(vic>=93 && vic<=95){
            f.vendor[7]=0x20;
            f.vendor[8]=uint8_t(96-vic);
            f.avi[7]=0;
            f.avi[3]=0;
            f.avi[3]=checksum(f.avi.data(),f.avi.size());
        }
        f.vendor[3]=checksum(f.vendor.data(),28);
        return f;
    }
    bool intact()const{
        return !checksum(avi.data(),avi.size()) && !checksum(vendor.data(),vendor.size());
    }
};
inline std::optional<HdmiFrames> signal(const Sink& sink,unsigned vic,int w,int h){
    if(!sink.allows(vic))return {};
    if(vic>=93 && vic<=97){
        if(w!=3840 || h!=2160)return {};
    }else if(vic==16 || (vic>=31 && vic<=34)){
        if(w!=1920 || h!=1080)return {};
    }else return {};
    return HdmiFrames(uint8_t(vic));
}
inline const char *sinkDescription(SinkStatus s){
    switch(s){
    case SinkStatus::Invalid:return "Invalid or ambiguous EDID";
    case SinkStatus::NoDolby:return "No Dolby Vision block";
    case SinkStatus::Legacy:return "Dolby Vision with HDMI 1.4b signalling";
    case SinkStatus::LowLatencyOnly:return "Low-latency mode only";
    case SinkStatus::NoFullRange:return "RGB range selection unavailable";
    case SinkStatus::Standard:return "Standard DV with selectable RGB range";
    default:return "No EDID capture";
    }
}
}
