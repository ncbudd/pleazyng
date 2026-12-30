// SPDX-License-Identifier: GPL-3.0-or-later
    std::vector<feeds::Item> channels;
    TextBox filterText;
    void listChannels(size_t firstRow) {
        ++generation;pairing=true;
        clear(L"Channels and podcast episodes");
        button(L"‹  Back",[this]{refreshHome();}).Focus(FocusState::Programmatic);
        filterText.PlaceholderText(L"Filter by channel or episode");
        append(filterText);
        button(L"Search",[this]{listChannels(0);});
        button(picking?L"Select to play instead":L"Select channels for multiview",[this]{picking=!picking;listChannels(0);});
        if(tiles.size()>=2)button(L"Start multiview",[this]{openGrid();});
        if(firstRow)button(L"Previous page",[this,firstRow]{listChannels(firstRow-limit);});
        auto filter=lower(S(filterText.Text()));
        size_t n=0;
        for(auto const& channel:channels) {
            if(!filter.empty()&&lower(channel.title).find(filter)==S::npos)continue;
            if(n++<firstRow)continue;
            if(n>firstRow+limit) {
                button(L"Next page",[this,firstRow]{listChannels(firstRow+limit);});break;
            }
            button(channel.title,[this,channel]{
                SourceLink source{channel.url,{},{}};
                source.info.audio=channel.audio;
                if(picking&&!channel.audio) {
                    addTile(channel.title,source,!channel.episode);
                    if(tiles.size()==2)button(L"Start multiview",[this]{openGrid();});
                } else play({L"",channel.title,channel.audio?L"audio":channel.episode?L"video":L"tvchannel"},source);
            });
            if(!channel.episode&&!channel.audio&&!picking)button(L"Record   •   "+channel.title,[this,channel]{
                recordOptions(channel.title,channel.url);
            });
            if(channel.episode||channel.audio) {
                S path=Uri(channel.url).Path().c_str();
                auto dot=path.rfind(L'.');
                S ext=dot==S::npos?L"":lower(path.substr(dot));
                if(offlineType(ext))button(L"Download episode",[this,channel,ext]{
                    confirmCopy({L"",channel.title,channel.audio?L"audio":L"video",0,false,ext},channel.url);
                });
            }
        }
        if(!n)append(label(L"No matching items."));
    }
    fire_and_forget loadChannels() {
        auto id=++generation;
        try {
            auto location=Uri(address(S(url.Text())));
            status.Text(L"Loading playlist or podcast…");
            HttpRequestMessage req(HttpMethod::Get(),location);
            auto reply=co_await client.SendRequestAsync(req,HttpCompletionOption::ResponseHeadersRead);
            reply.EnsureSuccessStatusCode();
            auto data=co_await bounded(reply,4u<<20);
            if(id!=generation)co_return;
            apartment_context ui;
            std::vector<feeds::Item> result;
            co_await resume_background();
            try {
                auto xml=to_hstring(std::string_view((char*)data.data(),data.Length()));
                result=feeds::parse(location,S(xml));
            }catch(...){}
            co_await ui;
            if(id!=generation)co_return;
            if(result.empty())throw hresult_invalid_argument();
            channels=std::move(result);filterText.Text(L"");listChannels(0);
        }catch(...){if(id==generation)status.Text(L"Enter an M3U list, RSS or Atom feed. For HLS, use Play URL.");}
    }
