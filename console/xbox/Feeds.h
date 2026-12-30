// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <winrt/Windows.Data.Xml.Dom.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <sstream>
#include <vector>
#include <string>

namespace feeds {
using namespace winrt;
using namespace Windows::Foundation;
struct Item {std::wstring title, url;bool audio,episode;};
inline std::vector<Item> parse(Uri const& origin,std::wstring const& text) {
    std::vector<Item> list;
    auto add=[&](std::wstring title,std::wstring url,bool audio,bool episode=false) {
        if(list.size()>=10000||url.empty()||url.size()>8192)return;
        try {
            auto resolved=origin.CombineUri(url);
            auto scheme=resolved.SchemeName();
            if((scheme!=L"https"&&scheme!=L"http")||(origin.SchemeName()==L"https"&&scheme!=L"https")||
               resolved.Host().empty()||!resolved.UserName().empty()||!resolved.Password().empty())return;
            if(title.empty())title=std::wstring(resolved.Host())+L"   •   "+std::to_wstring(list.size()+1);
            list.push_back({title.substr(0,320),std::wstring(resolved.AbsoluteUri()),audio,episode});
        }catch(hresult_error const&) {}
    };
    if(text.empty()||text.size()>(4u<<20))return list;
    auto start=text.find_first_not_of(L" \r\n\t\ufeff");
    if(start==std::wstring::npos)return list;
    if(text[start]==L'<') {
        using namespace Windows::Data::Xml::Dom;
        XmlDocument xml;
        XmlLoadSettings settings;settings.ProhibitDtd(true);settings.ResolveExternals(false);settings.MaxElementDepth(48);
        xml.LoadXml(text.substr(start),settings);
        // Atom typically declares a default namespace. Match the children
        // of each entry, never the feed's own link or a web alternate.
        auto entries=xml.SelectNodes(L"/rss/channel/item");
        bool atom=entries.Size()==0;
        if(atom)entries=xml.SelectNodes(L"/*[local-name()='feed']/*[local-name()='entry']");
        for(auto const& element:entries) {
            if(list.size()>=10000)break;
            auto title=element.SelectSingleNode(L"*[local-name()='title']");
            auto links=element.SelectNodes(atom?L"*[local-name()='link' and @rel='enclosure' and @href]":L"enclosure[@url]");
            for(auto const& enclosure:links) {
                auto link=enclosure.SelectSingleNode(atom?L"@href":L"@url");
                auto type=enclosure.SelectSingleNode(L"@type");
                std::wstring mime=type?std::wstring(type.InnerText()):L"";
                bool video=mime.starts_with(L"video/");
                if(!link || (!mime.empty()&&!video&&!mime.starts_with(L"audio/")))continue;
                auto count=list.size();
                add(title?std::wstring(title.InnerText()):L"",std::wstring(link.InnerText()),!video,true);
                if(count!=list.size())break;
            }
        }
    } else {
        // Segmented HLS belongs in the media player. Never list fragments as channels.
        if(text.find(L"#EXT-X-")!=std::wstring::npos)return list;
        std::wistringstream lines(text.substr(start));
        std::wstring line,title;
        while(list.size()<10000&&std::getline(lines,line)) {
            auto n=line.find_first_not_of(L" \t\r");
            if(n==std::wstring::npos)continue;
            line=line.substr(n,line.find_last_not_of(L" \t\r")-n+1);
            if(line.starts_with(L"#EXTINF:")) {
                bool quote=false;title.clear();
                for(size_t i=8;i<line.size();++i) {
                    if(line[i]==L'"')quote=!quote;
                    if(!quote&&line[i]==L','){title=line.substr(i+1);break;}
                }
            } else if(line[0]!=L'#') {
                if(line.find(L'|')==std::wstring::npos)add(title,line,false);
                title.clear();
            }
        }
    }
    return list;
}
}
