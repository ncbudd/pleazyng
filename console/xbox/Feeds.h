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
struct Item {std::wstring title, url;bool audio;};
inline std::vector<Item> parse(Uri const& origin,std::wstring const& text) {
    std::vector<Item> list;
    auto add=[&](std::wstring title,std::wstring url,bool audio) {
        if(list.size()>=10000||url.empty()||url.size()>8192)return;
        try {
            auto resolved=origin.CombineUri(url);
            auto scheme=resolved.SchemeName();
            if((scheme!=L"https"&&scheme!=L"http")||(origin.SchemeName()==L"https"&&scheme!=L"https")||
               resolved.Host().empty()||!resolved.UserName().empty()||!resolved.Password().empty())return;
            if(title.empty())title=std::wstring(resolved.Host())+L"   •   "+std::to_wstring(list.size()+1);
            list.push_back({title.substr(0,320),std::wstring(resolved.AbsoluteUri()),audio});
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
        for(auto const& element:xml.SelectNodes(L"/rss/channel/item")) {
            if(list.size()>=10000)break;
            auto link=element.SelectSingleNode(L"enclosure/@url");
            auto title=element.SelectSingleNode(L"title");
            if(link)add(title?std::wstring(title.InnerText()):L"",std::wstring(link.InnerText()),true);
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
