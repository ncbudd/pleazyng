// SPDX-License-Identifier: GPL-3.0-or-later
// Open Watch Party v1. Relay routes and message fields follow packages/openwatchparty.
// Keep library IDs, locations, access tokens and local file names out of these messages.
#pragma once
#include <winrt/Windows.Data.Json.h>
#include <algorithm>
#include <chrono>
#include <cmath>
#include <string>
namespace together {
using namespace winrt;
using namespace Windows::Data::Json;
using Text=std::wstring;
using Ms=int64_t;
inline Ms now(){return std::chrono::duration_cast<std::chrono::milliseconds>(std::chrono::steady_clock::now().time_since_epoch()).count();}
inline void check(bool valid){if(!valid)throw hresult_invalid_argument();}
inline Text normalize(Text raw) {
    Text result;
    for(auto c:raw) {
        if(c=='-'||c==' '||c=='\t')continue;
        if(c>='a'&&c<='z')c-=32;
        check(c && wcschr(L"23456789ABCDEFGHJKMNPQRSTUVWXYZ",c));
        result+=c;
    }
    check(result.size()==6);return result;
}
inline Text endpoint(Text const& code) {
    check(code.size()==6);
    if(wcschr(L"2345678",code[0]))return L"wss://na.relay.openwatch.party/v1/ws";
    if(wcschr(L"9ABCDEF",code[0]))return L"wss://eu.relay.openwatch.party/v1/ws";
    if(wcschr(L"GHJKMNP",code[0]))return L"wss://asia.relay.openwatch.party/v1/ws";
    throw hresult_invalid_argument();
}
inline JsonObject msg(Text type) {
    JsonObject m;m.SetNamedValue(L"type",JsonValue::CreateStringValue(type));return m;
}
inline void put(JsonObject const& m,hstring const& k,Ms n){m.SetNamedValue(k,JsonValue::CreateNumberValue(double(n)));}
inline Ms number(JsonObject const& o,hstring const& k,Ms max=9007199254740991LL) {
    auto n=o.GetNamedNumber(k);
    check(n>=0&&n<=double(max)&&floor(n)==n);return Ms(n);
}
inline JsonObject describe(Text const& title,Ms length,Ms position) {
    check(!title.empty()&&title.size()<=512&&title.find(L"://")==Text::npos&&length>0&&length<=604800000);
    for(auto c:title)check(c>=32);
    JsonObject info;
    info.SetNamedValue(L"kind",JsonValue::CreateStringValue(L"video"));
    info.SetNamedValue(L"title",JsonValue::CreateStringValue(title));
    put(info,L"durationMs",length);
    auto m=msg(L"setMedia");m.SetNamedValue(L"media",info);put(m,L"positionMs",std::clamp<Ms>(position,0,length));return m;
}
struct Room {
    Text code,peer,phase;
    Ms epoch{-1},revision{},length{},position{},at{},shift{};
    double rate{1};
    bool host{},matched{};
    unsigned count{};
    Ms target(Ms t)const{
        auto delta=phase==L"playing"?std::max<Ms>(0,t+shift-at):0;
        return std::min(length,position+Ms(delta*rate));
    }
    bool accept(JsonObject const& event,bool joined,Text const& title,Ms duration) {
        auto r=joined?event.GetNamedObject(L"room"):event;
        auto next=number(r,L"rev"),mediaEpoch=number(r,L"epoch");
        if(next<=revision||mediaEpoch<epoch)return false;
        Text received(r.GetNamedString(L"code"));
        check(normalize(received)==received&&(code.empty()||code==received));
        if(joined) {
            check(!revision&&Text(event.GetNamedString(L"code"))==received);
            peer=event.GetNamedObject(L"you").GetNamedString(L"peerId");
            check(!peer.empty()&&peer.size()<=16);
        }
        auto people=r.GetNamedArray(L"participants");
        bool present=false;unsigned hosts=0;count=0;
        for(auto const& v:people){
            auto person=v.GetObject();
            if(person.GetNamedBoolean(L"host"))hosts++;
            if(person.GetNamedBoolean(L"connected"))++count;
            if(Text(person.GetNamedString(L"peerId"))==peer) {
                check(!present&&person.GetNamedBoolean(L"connected"));
                host=person.GetNamedBoolean(L"host");present=true;
            }
        }
        check(present&&hosts==1);
        phase=r.GetNamedString(L"phase");
        check(phase==L"playing"||phase==L"paused"||phase==L"waiting"||phase==L"idle");
        rate=r.GetNamedNumber(L"rate");check(rate>=0.5&&rate<=2);
        if(mediaEpoch!=epoch) {
            auto media=event.GetNamedObject(L"media",nullptr);
            matched=false;length=0;
            if(media){
                length=number(media,L"durationMs",604800000);
                check(length>0&&std::abs(length-duration)<=1500&&Text(media.GetNamedString(L"title"))==title);
                matched=true;
            }
        }
        check((phase==L"idle")==!matched);
        position=number(r,L"positionMs",604800000);at=number(r,L"atMs");
        check(position<=length);
        code=received;revision=next;epoch=mediaEpoch;return true;
    }
    JsonObject status(Text state,Ms duration)const {
        auto m=msg(L"status");put(m,L"epoch",epoch);put(m,L"offsetMs",0);
        m.SetNamedValue(L"player",JsonValue::CreateStringValue(state));
        if(matched){
            JsonObject match;match.SetNamedValue(L"state",JsonValue::CreateStringValue(L"matched"));
            put(match,L"deltaMs",duration-length);m.SetNamedValue(L"match",match);
        }else m.SetNamedValue(L"match",JsonValue::CreateNullValue());
        return m;
    }
};
}
