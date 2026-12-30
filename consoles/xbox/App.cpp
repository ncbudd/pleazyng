// SPDX-License-Identifier: GPL-3.0-or-later
// C++/WinRT, programmatic UWP XAML. No desktop window or external player.
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.ApplicationModel.Activation.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Data.Json.h>
#include <winrt/Windows.Storage.h>
#include <winrt/Windows.Storage.Streams.h>
#include <winrt/Windows.Storage.Pickers.h>
#include <winrt/Windows.Media.Core.h>
#include <winrt/Windows.Media.Playback.h>
#include <winrt/Windows.Media.Protection.h>
#include <winrt/Windows.UI.h>
#include <winrt/Windows.UI.Core.h>
#include <winrt/Windows.UI.Xaml.h>
#include <winrt/Windows.UI.Xaml.Controls.h>
#include <winrt/Windows.UI.Xaml.Controls.Primitives.h>
#include <winrt/Windows.UI.Xaml.Input.h>
#include <winrt/Windows.UI.Xaml.Media.h>
#include <winrt/Windows.UI.Xaml.Media.Imaging.h>
#include <winrt/Windows.Web.Http.h>
#include <winrt/Windows.Web.Http.Filters.h>
#include <winrt/Windows.Web.Http.Headers.h>
#include <chrono>
#include <string>
#include <vector>
#include <functional>
#include <algorithm>
#include <cwctype>
#include "routes.h"

using namespace winrt;
using namespace Windows::Foundation;
using namespace Windows::Data::Json;
using namespace Windows::Storage;
using namespace Windows::Media::Playback;
using namespace Windows::Media::Protection;
using namespace Windows::UI::Xaml;
using namespace Windows::UI::Xaml::Controls;
using namespace Windows::UI::Core;
using namespace Windows::Web::Http;
using namespace pleazyng;
using S = std::wstring;

namespace {
S str(JsonObject const& obj, hstring const& key) {
    if (!obj || !obj.HasKey(key)) return {};
    auto v = obj.Lookup(key);
    if (v.ValueType()==JsonValueType::String) return S(v.GetString());
    if (v.ValueType()==JsonValueType::Number) return std::to_wstring(static_cast<int64_t>(v.GetNumber()));
    return {};
}
int64_t integer(JsonObject const& obj, hstring const& key) {
    return _wtoi64(str(obj,key).c_str());
}
bool flag(JsonObject const& obj, hstring const& key) {
    return obj && (obj.GetNamedBoolean(key,false) || integer(obj,key)==1);
}
JsonArray array(JsonObject const& obj, hstring const& key) {
    return obj ? obj.GetNamedArray(key,JsonArray{}) : JsonArray{};
}
JsonObject first(JsonObject const& obj, hstring const& key) {
    auto a=array(obj,key);
    return a.Size()?a.GetObjectAt(0):JsonObject{nullptr};
}
S encode(S const& s) { return S(Uri::EscapeComponent(s)); }
S lower(S s) {
    std::transform(s.begin(),s.end(),s.begin(),[](wchar_t c){ return std::towlower(c); });
    return s;
}
S address(S const& value) {
    Uri uri(value);
    if ((uri.SchemeName()!=L"https" && uri.SchemeName()!=L"http") || uri.Host().empty() ||
        !uri.UserName().empty() || !uri.Password().empty() || !uri.Fragment().empty())
        throw hresult_invalid_argument();
    return S(uri.AbsoluteUri());
}
Capabilities probe() {
    Capabilities c;
    try {
        ProtectionCapabilities support;
        auto can=[&](S size, S display) {
            S type=L"video/mp4;codecs=\"hvc1,mp4a\";features=\""+size+
                L",decode-bitrate=20000,decode-fps=30,decode-bpc=10"+display+L"\"";
            return support.IsTypeSupported(type,L"com.microsoft.playready.hardware")==ProtectionCapabilityResult::Probably;
        };
        S hd=L"decode-res-x=1920,decode-res-y=1080", uhd=L"decode-res-x=3840,decode-res-y=2160";
        c.main10=can(hd,L"");
        c.uhd=can(uhd,L",display-res-x=3840,display-res-y=2160,display-bpc=8");
        c.hdr=can(c.uhd?uhd:hd,L",display-bpc=10,hdr=1");
    } catch (...) {}
    return c;
}
Source inspect(JsonObject const& media, bool plex) {
    Source s;
    auto streams=plex?array(first(media,L"Part"),L"Stream"):array(media,L"MediaStreams");
    auto number=[&](hstring a,hstring b){return static_cast<unsigned>(integer(media,plex?a:b));};
    s.width=number(L"width",L"Width"); s.height=number(L"height",L"Height");
    S codec=lower(str(media,L"videoCodec"));
    for (auto const& item:streams) {
        auto video=item.GetObject();
        if (plex?integer(video,L"streamType")!=1:str(video,L"Type")!=L"Video") continue;
        codec=lower(str(video,plex?L"codec":L"Codec"));
        s.width=static_cast<unsigned>(integer(video,plex?L"width":L"Width"));
        s.height=static_cast<unsigned>(integer(video,plex?L"height":L"Height"));
        s.profile=static_cast<unsigned>(integer(video,plex?L"DOVIProfile":L"DvProfile"));
        s.compatibility=static_cast<unsigned>(integer(video,plex?L"DOVIBLCompatID":L"DvBlSignalCompatibilityId"));
        s.el=flag(video,plex?L"DOVIELPresent":L"DvElPresentFlag");
        s.rpu=flag(video,plex?L"DOVIRPUPresent":L"DvRpuPresentFlag");
        S range=lower(str(video,L"VideoRangeType")+str(video,L"VideoRange"));
        S curve=lower(str(video,plex?L"colorTrc":L"ColorTransfer"));
        s.dolby=flag(video,L"DOVIPresent") || range.find(L"dovi")!=S::npos || range.find(L"dolby")!=S::npos;
        if (curve==L"smpte2084" || range.find(L"hdr10")!=S::npos) s.transfer=Transfer::pq;
        else if (curve==L"arib-std-b67" || range.find(L"hlg")!=S::npos) s.transfer=Transfer::hlg;
        else if (curve==L"bt709") s.transfer=Transfer::sdr;
        break;
    }
    s.hevc=codec==L"hevc" || codec==L"h265" || codec==L"dvhe" || codec==L"dvh1";
    return s;
}
struct LibraryPage { S id, title, query; unsigned offset{}; bool live{}; };
struct Entry { S id, title, type; int64_t ticks{}; bool folder{}; };
struct SourceLink { S original, fallback; Source info; };
constexpr wchar_t agent[]=L"Pleazyng-Xbox";
constexpr int64_t second=10000000;
constexpr unsigned limit=36;
}

struct App : ApplicationT<App> {
    Grid root;
    StackPanel page;
    TextBlock status;
    ScrollViewer scroll;
    TextBox server, username, search, url;
    PasswordBox secret;
    ComboBox provider;
    ToggleSwitch automatic;
    MediaPlayerElement screen;
    MediaPlayer engine{nullptr};
    DispatcherTimer timer;
    HttpClient client{nullptr};
    S origin, token, user, session;
    bool plex{}, converted{}, playing{};
    uint64_t generation{};
    Entry current;
    SourceLink links;
    std::vector<LibraryPage> history;
    TextBlock label(S const& value, double size=22) {
        TextBlock t;
        t.Text(value); t.FontSize(size); t.TextWrapping(TextWrapping::Wrap);
        t.Margin({0,4,0,8});
        return t;
    }
    void append(UIElement const& node) { page.Children().Append(node); }
    Button button(S const& title, std::function<void()> run) {
        Button b;
        b.Content(box_value(hstring(title)));
        b.HorizontalAlignment(HorizontalAlignment::Stretch);
        b.HorizontalContentAlignment(HorizontalAlignment::Left);
        b.Padding({16,10,16,10}); b.FontSize(21); b.Margin({0,2,0,2});
        b.Click([this,run](auto const&,auto const&){
            try { run(); } catch (...) { status.Text(L"Unable to open this item."); }
        });
        append(b);
        return b;
    }
    void clear(S const& text) {
        page.Children().Clear();
        status.Text(text);
        scroll.ChangeView(nullptr,box_value(0.0).as<IReference<double>>(),nullptr,true);
    }
    void home() {
        ++generation; history.clear(); token.clear(); origin.clear(); user.clear();
        secret.Password(L""); search.Text(L""); url.Text(L"");
        clear(L"Connect a library or open a stream");
        append(provider); append(server); append(username); append(secret);
        button(L"Connect",[this]{connect();});
        append(url);
        button(L"Play URL",[this]{
            auto value=address(S(url.Text()));
            play({L"",L"Direct stream",L""},{value,{},{}});
        });
        button(L"Browse local files",[this]{pick();});
        append(automatic);
        auto c=probe();
        append(label(S(L"System reports   HEVC Main10 ")+(c.main10?L"available":L"unknown")+
            (c.uhd?L"   •   4K":L"   •   4K unconfirmed")+(c.hdr?L"   •   HDR10":L"   •   HDR unconfirmed")+
            L"\nFEL reconstruction and native Dolby Vision output unavailable in the system player.",17));
        provider.Focus(FocusState::Programmatic);
    }
    void OnLaunched(Windows::ApplicationModel::Activation::LaunchActivatedEventArgs const&) {
        root.Background(Media::SolidColorBrush(Windows::UI::Color{255,15,18,24}));
        root.RequestedTheme(ElementTheme::Dark);
        StackPanel shell;
        shell.Margin({70,38,70,36});
        auto name=label(L"Pleazyng",36);
        name.Foreground(Media::SolidColorBrush(Windows::UI::Color{255,91,223,187}));
        shell.Children().Append(name);
        shell.Children().Append(status); status.FontSize(21); status.TextWrapping(TextWrapping::Wrap);
        scroll.Content(page);
        scroll.VerticalScrollMode(ScrollMode::Enabled);
        scroll.VerticalScrollBarVisibility(ScrollBarVisibility::Auto);
        shell.Children().Append(scroll);
        root.Children().Append(shell);
        root.Children().Append(screen);
        screen.Visibility(Visibility::Collapsed);
        screen.AreTransportControlsEnabled(true);
        screen.AutoPlay(false);
        screen.TransportControls().IsFullWindowButtonVisible(false);
        root.SizeChanged([this](auto const&, SizeChangedEventArgs const& e){
            scroll.Height(std::max(200.,double(e.NewSize().Height)-204));
        });
        for (auto title:{L"Jellyfin",L"Emby",L"Plex"}) provider.Items().Append(box_value(hstring(title)));
        provider.SelectedIndex(0);
        provider.SelectionChanged([this](auto const&,auto const&){
            username.Visibility(provider.SelectedIndex()==2?Visibility::Collapsed:Visibility::Visible);
            secret.Password(L""); username.Text(L"");
        });
        server.PlaceholderText(L"Server URL including https://");
        username.PlaceholderText(L"Username • leave blank to use an access token");
        secret.PlaceholderText(L"Password or access token");
        url.PlaceholderText(L"Direct video, audio or HLS URL");
        search.PlaceholderText(L"Search this library");
        automatic.Header(box_value(L"Dolby Vision compatibility"));
        automatic.OnContent(box_value(L"Automatic")); automatic.OffContent(box_value(L"Off"));
        auto prefs=ApplicationData::Current().LocalSettings().Values();
        automatic.IsOn(!prefs.HasKey(L"dvAuto") || unbox_value_or<bool>(prefs.Lookup(L"dvAuto"),true));
        automatic.Toggled([this,prefs](auto const&,auto const&){prefs.Insert(L"dvAuto",box_value(automatic.IsOn()));});
        auto filter=Filters::HttpBaseProtocolFilter();
        filter.AllowAutoRedirect(false); filter.UseProxy(false);
        filter.AutomaticDecompression(true); filter.CookieUsageBehavior(Filters::HttpCookieUsageBehavior::NoCookies);
        client=HttpClient(filter);
        client.DefaultRequestHeaders().UserAgent().ParseAdd(L"Pleazyng/1.0");
        SystemNavigationManager::GetForCurrentView().BackRequested([this](auto const&,BackRequestedEventArgs const& args){
            if (playing || !history.empty() || !origin.empty()) {args.Handled(true); back();}
        });
        timer.Interval(std::chrono::seconds(12));
        timer.Tick([this](auto const&,auto const&){progress(L"Progress");});
        auto w=Window::Current(); w.Content(root); w.Activate();
        home();
    }
    void back() {
        if (playing) { stop(false); return; }
        if (history.size()<2) { home(); return; }
        history.pop_back(); browse(history.back(),false);
    }
    IAsyncOperation<JsonObject> request(S path, S body=L"") {
        HttpRequestMessage msg(body.empty()?HttpMethod::Get():HttpMethod::Post(),Uri(origin+path));
        auto h=msg.Headers();
        h.TryAppendWithoutValidation(L"Accept",L"application/json");
        if (plex) {
            h.Insert(L"X-Plex-Client-Identifier",agent);
            h.Insert(L"X-Plex-Product",L"Pleazyng");
            h.Insert(L"X-Plex-Token",token);
        } else {
            h.TryAppendWithoutValidation(L"X-Emby-Authorization",L"MediaBrowser Client=\"Pleazyng\", Device=\"Xbox\", DeviceId=\"Pleazyng-Xbox\", Version=\"1.0\"");
            if(!token.empty()) h.Insert(L"X-Emby-Token",token);
        }
        if (!body.empty()) msg.Content(HttpStringContent(body,Windows::Storage::Streams::UnicodeEncoding::Utf8,L"application/json"));
        auto response=co_await client.SendRequestAsync(msg);
        response.EnsureSuccessStatusCode();
        auto data=co_await response.Content().ReadAsStringAsync();
        if (data.empty()) co_return JsonObject{};
        co_return JsonObject::Parse(data);
    }
    fire_and_forget connect() {
        auto id=++generation;
        try {
            origin=address(S(server.Text()));
            if (origin.find(L'?')!=S::npos) throw hresult_invalid_argument();
            while (origin.back()==L'/') origin.pop_back();
            plex=provider.SelectedIndex()==2;
            token.clear(); user.clear();
            S pass(secret.Password()); secret.Password(L"");
            status.Text(L"Connecting…");
            if (!plex && !username.Text().empty()) {
                JsonObject login;
                login.SetNamedValue(L"Username",JsonValue::CreateStringValue(username.Text()));
                login.SetNamedValue(L"Pw",JsonValue::CreateStringValue(pass));
                auto auth=co_await request(L"/Users/AuthenticateByName",S(login.Stringify()));
                if(id!=generation) co_return;
                token=str(auth,L"AccessToken"); user=str(auth.GetNamedObject(L"User"),L"Id");
            } else {
                if (pass.empty() || pass.find_first_of(L"\r\n")!=S::npos) throw hresult_invalid_argument();
                token=pass;
                if(!plex) {
                    auto me=co_await request(L"/Users/Me");
                    if(id!=generation) co_return;
                    user=str(me,L"Id");
                }
            }
            if (token.empty() || (!plex && user.empty())) throw hresult_invalid_argument();
            history.clear(); browse({L"",L"Libraries"});
        } catch (...) {
            if(id==generation) { home(); status.Text(L"Connection failed. Check the server, credentials and certificate."); }
        }
    }
    fire_and_forget browse(LibraryPage p, bool push=true) {
        auto id=++generation;
        try {
            if (push) history.push_back(p);
            clear(L"Loading…");
            auto backButton=button(history.size()>1?L"‹  Back":L"Sign out",[this]{back();});
            backButton.Focus(FocusState::Programmatic);
            S path;
            bool top=p.id.empty() && !p.live && p.query.empty();
            if (plex) {
                if(top) path=L"/library/sections";
                else if(!p.query.empty()) path=L"/search?query="+encode(p.query);
                else if(p.id.starts_with(L"section:")) path=L"/library/sections/"+encode(p.id.substr(8))+L"/all";
                else path=L"/library/metadata/"+encode(p.id)+L"/children";
                path+=(path.find(L'?')==S::npos?L"?X-Plex-Container-Start=":L"&X-Plex-Container-Start=")+std::to_wstring(p.offset)+L"&X-Plex-Container-Size=36";
            } else {
                path=p.live?L"/LiveTv/Channels?UserId="+encode(user):L"/Users/"+encode(user)+(top?L"/Views?":L"/Items?Fields=MediaSources,UserData,Overview&SortBy=SortName");
                if (!p.id.empty()) path+=L"&ParentId="+encode(p.id);
                if (!p.query.empty()) path+=L"&Recursive=true&SearchTerm="+encode(p.query);
                path+=L"&StartIndex="+std::to_wstring(p.offset)+L"&Limit=36";
            }
            auto result=co_await request(path);
            if(id!=generation) co_return;
            auto container=plex?result.GetNamedObject(L"MediaContainer"):result;
            auto items=array(container,plex?(top?L"Directory":L"Metadata"):L"Items");
            status.Text(p.title);
            if (top) {
                append(search);
                button(L"Search",[this]{if(!search.Text().empty())browse({L"",L"Search results",S(search.Text())});});
                if (!plex) button(L"Live TV",[this]{browse({L"",L"Live TV",L"",0,true});});
            }
            if (p.offset) button(L"Previous page",[this,p]() mutable {p.offset-=limit;history.back()=p;browse(p,false);});
            unsigned shown=0;
            for(auto const& item:items) {
                if(shown++>=limit) break;
                auto row=item.GetObject();
                Entry e;
                e.id=str(row,plex?(top?L"key":L"ratingKey"):L"Id");
                e.title=str(row,plex?L"title":L"Name");
                e.type=lower(str(row,plex?L"type":L"Type"));
                if(e.id.empty()) continue;
                e.folder=top || (plex?(e.type==L"show" || e.type==L"season" || e.type==L"artist" || e.type==L"album" || e.type==L"collection"):flag(row,L"IsFolder"));
                if(top && plex) e.id=L"section:"+e.id;
                auto state=row.GetNamedObject(L"UserData",nullptr);
                e.ticks=plex?integer(row,L"viewOffset")*10000:integer(state,L"PlaybackPositionTicks");
                bool watched=plex?integer(row,L"viewCount")>0:flag(state,L"Played");
                button((e.folder?L"›  ":watched?L"✓  ":L"▶  ")+e.title+(e.ticks>0?L"   •   Resume "+std::to_wstring(e.ticks/second/60)+L" min":L""),
                    [this,e]{if(e.folder) browse({e.id,e.title});else open(e);});
            }
            if(!items.Size()) append(label(L"No titles found."));
            if(items.Size()>=limit && p.query.empty()) button(L"Next page",[this,p]() mutable {p.offset+=limit;history.back()=p;browse(p,false);});
        } catch (...) { if(id==generation) status.Text(L"Library unavailable. Go back and check your connection."); }
    }
    fire_and_forget open(Entry e) {
        auto id=++generation;
        try {
            status.Text(L"Checking playback options…");
            SourceLink src;
            session=S(to_hstring(Windows::Foundation::GuidHelper::CreateNewGuid()));
            session=session.substr(1,36);
            if (plex) {
                auto r=co_await request(L"/library/metadata/"+encode(e.id));
                if(id!=generation) co_return;
                auto metadata=first(r.GetNamedObject(L"MediaContainer"),L"Metadata");
                auto media=first(metadata,L"Media");
                auto part=first(media,L"Part");
                S path=str(part,L"key");
                if (!path.starts_with(L"/library/parts/") || path.find_first_of(L"?#\\")!=S::npos)
                    throw hresult_invalid_argument();
                src.original=origin+path+L"?X-Plex-Token="+encode(token);
                src.info=inspect(media,true);
                if(e.type!=L"track") src.fallback=origin+L"/video/:/transcode/universal/start.m3u8?path="+
                    encode(L"/library/metadata/"+e.id)+L"&mediaIndex=0&partIndex=0&protocol=hls&directPlay=0&directStream=0&videoResolution=1920x1080&maxVideoBitrate=14000&videoQuality=100&session="+session+
                    L"&X-Plex-Client-Identifier=Pleazyng-Xbox&X-Plex-Platform=Xbox&X-Plex-Product=Pleazyng&X-Plex-Token="+encode(token);
            } else {
                auto r=co_await request(L"/Users/"+encode(user)+L"/Items/"+encode(e.id)+L"?Fields=MediaSources,MediaStreams");
                if(id!=generation) co_return;
                auto media=first(r,L"MediaSources");
                if(!media) media=r;
                src.info=inspect(media,false);
                S base=origin+(e.type==L"audio"?L"/Audio/":L"/Videos/")+encode(e.id);
                S params=L"api_key="+encode(token)+L"&DeviceId=Pleazyng-Xbox&PlaySessionId="+session;
                S mediaId=str(media,L"Id");
                if(!mediaId.empty()) params+=L"&MediaSourceId="+encode(mediaId);
                src.original=base+L"/stream?static=true&"+params;
                if(e.type!=L"audio") src.fallback=base+L"/master.m3u8?VideoCodec=h264&AudioCodec=aac&MaxWidth=1920&MaxHeight=1080&MaxStreamingBitrate=14000000&MaxAudioChannels=2&AllowVideoStreamCopy=false&SegmentContainer=ts&"+params;
                if(e.type==L"tvchannel") src.original.clear();
            }
            src.info.audio=e.type==L"track" || e.type==L"audio";
            play(e,src);
        } catch (...) {if(id==generation)status.Text(L"No playable source. Check the server and access permissions.");}
    }
    fire_and_forget pick() {
        auto id=++generation;
        try {
            Pickers::FileOpenPicker picker;
            for(auto ext:{L".mkv",L".mp4",L".mov",L".webm",L".m4v",L".ts",L".mp3",L".flac",L".wav",L".m4a"})
                picker.FileTypeFilter().Append(ext);
            auto file=co_await picker.PickSingleFileAsync();
            if(!file || id!=generation) co_return;
            current={L"",S(file.DisplayName()),L""}; links={}; converted=false;
            start(Windows::Media::Core::MediaSource::CreateFromStorageFile(file));
        } catch (...) {if(id==generation)status.Text(L"Local files unavailable. Connect a library or enter a stream URL.");}
    }
    void play(Entry e, SourceLink src) {
        current=e; links=src;
        auto c=probe();
        c.server=!src.fallback.empty(); c.automatic=automatic.IsOn();
        auto route=select(src.info,c);
        converted=src.original.empty() || route==Path::convert;
        if(route==Path::unavailable || (converted && !c.server)) {
            status.Text(L"This title needs server conversion."); return;
        }
        stream();
    }
    void stream() {
        try {
            auto uri=Uri(converted?links.fallback:links.original);
            start(Windows::Media::Core::MediaSource::CreateFromUri(uri));
        } catch (...) {stop(true);}
    }
    void start(Windows::Media::Core::MediaSource const& source) {
        auto id=++generation;
        if(engine) {engine.Pause();screen.SetMediaPlayer(nullptr);engine.Close();}
        engine=MediaPlayer();
        auto dispatch=root.Dispatcher();
        status.Text(converted ? L"Server conversion" : L"System player");
        engine.MediaOpened([this,id,dispatch](auto const&,auto const&){
            dispatch.RunAsync(CoreDispatcherPriority::Normal,[this,id]{
                if(id!=generation || !engine) return;
                try {
                    auto session=engine.PlaybackSession();
                    if(current.ticks>0 && session.CanSeek() && current.ticks<session.NaturalDuration().count())
                        session.Position(TimeSpan{current.ticks});
                    engine.Play(); progress(L"Start"); timer.Start();
                }catch(...){stop(true);}
            });
        });
        engine.MediaFailed([this,id,dispatch](auto const&,auto const&){
            dispatch.RunAsync(CoreDispatcherPriority::Normal,[this,id]{
                if(id!=generation) return;
                if(!converted && !links.fallback.empty()) {
                    auto ticks=position();
                    if(ticks>0) current.ticks=ticks;
                    converted=true; timer.Stop(); stream();
                } else stop(true);
            });
        });
        engine.MediaEnded([this,id,dispatch](auto const&,auto const&){
            dispatch.RunAsync(CoreDispatcherPriority::Normal,[this,id]{if(id==generation) stop(false);});
        });
        engine.AutoPlay(false);
        playing=true;
        screen.SetMediaPlayer(engine);
        screen.Visibility(Visibility::Visible);
        page.IsHitTestVisible(false); scroll.Visibility(Visibility::Collapsed);
        screen.Focus(FocusState::Programmatic);
        engine.Source(MediaPlaybackItem(source));
    }
    int64_t position() {
        try {if(engine) return engine.PlaybackSession().Position().count();} catch (...) {}
        return 0;
    }
    fire_and_forget progress(S event) {
        if(current.id.empty() || !engine || !playing) co_return;
        try {
            auto sessionInfo=engine.PlaybackSession();
            auto ticks=position();
            bool paused=sessionInfo.PlaybackState()==MediaPlaybackState::Paused;
            if(plex) {
                S state=event==L"Stopped"?L"stopped":paused?L"paused":L"playing";
                co_await request(L"/:/timeline?ratingKey="+encode(current.id)+L"&key="+encode(L"/library/metadata/"+current.id)+
                    L"&state="+state+L"&time="+std::to_wstring(ticks/10000)+L"&duration="+std::to_wstring(sessionInfo.NaturalDuration().count()/10000));
            } else {
                JsonObject payload;
                payload.SetNamedValue(L"ItemId",JsonValue::CreateStringValue(current.id));
                payload.SetNamedValue(L"PositionTicks",JsonValue::CreateNumberValue(double(ticks)));
                payload.SetNamedValue(L"PlaySessionId",JsonValue::CreateStringValue(session));
                payload.SetNamedValue(L"IsPaused",JsonValue::CreateBooleanValue(paused));
                payload.SetNamedValue(L"PlayMethod",JsonValue::CreateStringValue(converted?L"Transcode":L"DirectPlay"));
                S path=L"/Sessions/Playing";
                if(event!=L"Start") path+=L"/"+event;
                co_await request(path,S(payload.Stringify()));
            }
        } catch (...) {} // A lost progress report must not stop playback.
    }
    void stop(bool failed) {
        ++generation; timer.Stop();
        if(!failed)progress(L"Stopped");
        playing=false;
        screen.Visibility(Visibility::Collapsed);
        page.IsHitTestVisible(true); scroll.Visibility(Visibility::Visible);
        try { screen.SetMediaPlayer(nullptr); if(engine)engine.Close(); } catch (...) {}
        engine=nullptr; links={};
        status.Text(failed?L"Playback failed. Check available codecs and server transcoding.":L"Playback finished.");
        if (page.Children().Size()) {
            auto first=page.Children().GetAt(0).try_as<Control>();
            if(first)first.Focus(FocusState::Programmatic);
        }
    }
};

int __stdcall wWinMain(void*, void*, wchar_t*, int) {
    init_apartment(apartment_type::single_threaded);
    Application::Start([](auto&&) { make<App>(); });
    return 0;
}
