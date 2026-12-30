// SPDX-License-Identifier: GPL-3.0-or-later
// Included in App. Local recordings remain on this account after sign-out.
    bool finishRecording{};
    Windows::Foundation::IAsyncInfo pendingRecordingRead{nullptr};
    // A stalled stream must not hold the recording open past its deadline or
    // prevent saving the last complete packets. Only cancel network reads.
    void stopRecordingRead() {
        finishRecording=true;
        auto pending=pendingRecordingRead;
        pendingRecordingRead=nullptr;
        if(pending)try{pending.Cancel();}catch(...){}
    }
    template<typename Operation>
    Operation recordingRead(uint64_t id,Operation op) {
        if(id) {
            if(id!=transfer||finishRecording) {
                op.Cancel();
                throw hresult_canceled();
            }
            pendingRecordingRead=op.template as<Windows::Foundation::IAsyncInfo>();
        }
        return op;
    }
    fire_and_forget watchRecording(uint64_t id,std::chrono::steady_clock::time_point deadline) {
        auto lifetime=get_strong();
        apartment_context ui;
        while(id==transfer&&copying&&!finishRecording) {
            if(std::chrono::steady_clock::now()>=deadline) {
                stopRecordingRead();
                co_return;
            }
            co_await resume_after(std::chrono::milliseconds(500));
            co_await ui;
        }
    }
    void recordOptions(S title,S address) {
        ++generation;pairing=true;
        clear(L"Record live TV   •   "+title);
        button(L"‹  Back",[this]{cancelCopy();}).Focus(FocusState::Programmatic);
        append(label(L"Direct MPEG-TS or clear HTTPS .m3u8 media playlist. Stay on this screen and keep the Xbox awake. Up to 4095 MiB per file. Recordings stay in On this Xbox after signing out."));
        TextBox delay;
        delay.Header(box_value(L"Start in minutes (0–1440)"));
        delay.PlaceholderText(L"Now");
        append(delay);
        for(unsigned minutes:{15,30,60,90,120,180,240}) {
            button(std::to_wstring(minutes)+L" minutes",[this,title,address,minutes,delay]{
                unsigned wait=0;
                if(!delay.Text().empty()&&!plz_delay_minutes(to_string(delay.Text()).c_str(),&wait)){
                    status.Text(L"Enter 0 to 1440 whole minutes or leave blank to start now.");return;
                }
                capture(title,address,minutes,wait);
            });
        }
    }
    IAsyncOperation<Windows::Storage::Streams::IBuffer> hlsBytes(S location,unsigned limit,uint64_t id) {
        Uri uri(location);
        if(uri.SchemeName()!=L"https"||!uri.UserName().empty()||!uri.Password().empty())throw hresult_invalid_argument();
        HttpRequestMessage request(HttpMethod::Get(),uri);
        auto response=co_await recordingRead(id,client.SendRequestAsync(request,HttpCompletionOption::ResponseHeadersRead));
        if(response.StatusCode()!=HttpStatusCode::Ok)throw hresult_invalid_argument();
        auto length=response.Content().Headers().ContentLength();
        if(length&&length.Value()>limit)throw hresult_invalid_argument();
        auto data=co_await bounded(response,limit,id);
        if(!data.Length()||(length&&length.Value()!=data.Length()))throw hresult_invalid_argument();
        co_return data;
    }
    IAsyncOperation<uint64_t> recordHls(S location,std::chrono::steady_clock::time_point end,unsigned seconds,uint64_t id,StorageFolder folder,
                                        Windows::Storage::Streams::IRandomAccessStream output) {
        apartment_context ui;
        auto base=to_string(location);
        auto list=std::make_unique<PlzPlaylist>();
        PlzHlsCursor cursor{};
        uint64_t total=0,check=0;
        unsigned stale=0;
        auto stopped=[&]{return finishRecording||id!=transfer||std::chrono::steady_clock::now()>=end||
                                cursor.duration>=seconds*1000u;};
        while(!stopped()) {
            Windows::Storage::Streams::IBuffer bytes{nullptr};
            try {bytes=co_await hlsBytes(location,PLZ_HLS_LIST,id);}
            catch(...) {if(stopped())break;throw;}
            if(stopped())break;
            std::string data(reinterpret_cast<const char*>(bytes.data()),bytes.Length());
            if(!plz_hls_parse(list.get(),data.data(),data.size(),&cursor))throw hresult_invalid_argument();
            for(unsigned i=list->first;i<list->count&&!stopped();++i) {
                if(!plz_hls_fits(&cursor,list.get(),i,seconds))co_return total;
                if(total>=check) {
                    auto space=co_await folder.Properties().RetrievePropertiesAsync(single_threaded_vector<hstring>({L"System.FreeSpace"}));
                    if(space.HasKey(L"System.FreeSpace")&&unbox_value_or<uint64_t>(space.Lookup(L"System.FreeSpace"),0)<(256u<<20))
                        co_return total;
                    check=total+(8u<<20);
                }
                char url[PLZ_HLS_URL];
                if(!plz_hls_path(base.c_str(),list->part[i].url,url))throw hresult_invalid_argument();
                if(stopped())break;
                Windows::Storage::Streams::IBuffer segment{nullptr};
                try {segment=co_await hlsBytes(S(to_hstring(url)),PLZ_HLS_PART,id);}
                catch(...) {if(stopped())break;throw;}
                if(stopped())break;
                if(!plz_hls_segment(segment.data(),segment.Length()))throw hresult_invalid_argument();
                if(segment.Length()>PLZ_TS_LIMIT-total)co_return total;
                if((co_await output.WriteAsync(segment))!=segment.Length())throw hresult_error(E_FAIL);
                total+=segment.Length();
                plz_hls_advance(&cursor,list.get(),i);
                if(id==transfer)status.Text(L"Recording HLS   •   "+std::to_wstring(total>>20)+L" MiB");
            }
            if(list->ended)break;
            stale=list->first==list->count?stale+1:0;
            if(stale>=8)throw hresult_error(E_FAIL);
            for(unsigned j=0;j<list->target*5&&!stopped();++j) {
                co_await resume_after(std::chrono::milliseconds(100));
                co_await ui;
            }
        }
        co_return total;
    }
    fire_and_forget capture(S name,S url,unsigned minutes,unsigned delay) {
        if(copying)co_return;
        auto lifetime=get_strong();
        PlzRecordWindow window{};
        if(!plz_record_plan(&window,std::time(nullptr),delay*60,minutes*60)){
            status.Text(L"Check the console clock and recording duration.");co_return;
        }
        copying=true;finishRecording=false;
        auto id=++transfer;
        StorageFile part{nullptr};
        bool saved=false;
        S note=L"Could not record. Check storage and use MPEG-TS or a clear HTTPS media playlist.";
        try {
            using namespace Windows::Storage::Streams;
            using namespace std::chrono;
            int budget=plz_record_phase(&window,std::time(nullptr));
            if(budget<0) {
                apartment_context ui;
                clear(L"Scheduled recording");
                append(label(name+L"   •   "+std::to_wstring(minutes)+L" minutes"));
                append(label(L"Keep this screen open and the console awake."));
                button(L"Cancel scheduled recording",[this]{cancelCopy();}).Focus(FocusState::Programmatic);
                do {
                    status.Text(L"Recording starts in "+std::to_wstring(-budget)+L" seconds");
                    co_await resume_after(std::chrono::seconds(1));
                    co_await ui;
                    if(id!=transfer)co_return;
                    budget=plz_record_phase(&window,std::time(nullptr));
                } while(budget<0);
            }
            if(!budget) {
                copying=false;
                clear(L"Recording window missed. Check the console clock.");
                button(L"‹  Back",[this]{cancelCopy();}).Focus(FocusState::Programmatic);
                co_return;
            }
            auto deadline=steady_clock::now()+std::chrono::seconds(budget);
            watchRecording(id,deadline);
            clear(L"Connecting to live TV…");
            button(L"Finish and save",[this,id]{if(id==transfer){status.Text(L"Finishing…");stopRecordingRead();}}).Focus(FocusState::Programmatic);
            button(L"Discard recording",[this]{cancelCopy();});
            bool hls=plz_hls_url(to_string(url).c_str());
            IInputStream input{nullptr};
            if(!hls) {
                HttpRequestMessage req(HttpMethod::Get(),Uri(url));
                auto response=co_await recordingRead(id,client.SendRequestAsync(req,HttpCompletionOption::ResponseHeadersRead));
                if(id!=transfer || response.StatusCode()!=HttpStatusCode::Ok)throw hresult_invalid_argument();
                input=co_await recordingRead(id,response.Content().ReadAsInputStreamAsync());
            }
            if(id!=transfer||finishRecording)throw hresult_canceled();
            auto folder=co_await ApplicationData::Current().LocalFolder().CreateFolderAsync(L"Offline",CreationCollisionOption::OpenIfExists);
            part=co_await ApplicationData::Current().TemporaryFolder().CreateFileAsync(L"Recording.part",CreationCollisionOption::GenerateUniqueName);
            auto output=co_await part.OpenAsync(FileAccessMode::ReadWrite);
            PlzTs ts{};
            Buffer block(PLZ_TS_CHUNK),aligned(PLZ_TS_CHUNK+187);
            uint64_t check=0;
            note=L"Recording saved to On this Xbox.";
            if(hls)ts.bytes=co_await recordHls(url,deadline,unsigned(budget),id,folder,output);
            while(!hls&&id==transfer&&!finishRecording&&steady_clock::now()<deadline) {
                if(ts.bytes>=check) {
                    auto space=co_await folder.Properties().RetrievePropertiesAsync(single_threaded_vector<hstring>({L"System.FreeSpace"}));
                    if(space.HasKey(L"System.FreeSpace")&&unbox_value_or<uint64_t>(space.Lookup(L"System.FreeSpace"),0)<(256u<<20)){
                        note=L"Saved early because storage is low.";break;
                    }
                    check=ts.bytes+(8u<<20);
                    if(id==transfer)status.Text(L"Recording   •   "+std::to_wstring(ts.bytes>>20)+L" MiB   /   "+std::to_wstring(minutes)+L" min limit");
                }
                if(id!=transfer||finishRecording)break;
                IBuffer chunk{nullptr};
                try {chunk=co_await recordingRead(id,input.ReadAsync(block,PLZ_TS_CHUNK,InputStreamOptions::Partial));}
                catch(...) {if(id!=transfer||finishRecording||steady_clock::now()>=deadline)break;throw;}
                if(id!=transfer||finishRecording||steady_clock::now()>=deadline)break;
                if(!chunk.Length()){if(ts.pending)throw hresult_invalid_argument();note=L"Stream ended. Saved the available recording.";break;}
                int n=plz_ts_feed(&ts,chunk.data(),chunk.Length(),aligned.data());
                if(n<0)throw hresult_invalid_argument();
                if(!n)continue;
                aligned.Length(n);
                if((co_await output.WriteAsync(aligned))!=unsigned(n))throw hresult_error(E_FAIL);
                if(ts.bytes>=PLZ_TS_LIMIT){note=L"Recording saved at the 4095 MiB limit.";break;}
            }
            if(id!=transfer||!plz_ts_ready(&ts)||!(co_await output.FlushAsync()))throw hresult_invalid_argument();
            output.Close();
            if(id!=transfer)throw hresult_canceled();
            name=name.substr(0,88);
            for(auto &c:name)if(c<32||wcschr(L"<>:\"/\\|?*",c))c=L'_';
            co_await part.MoveAsync(folder,L"TV - "+name+L".ts",NameCollisionOption::GenerateUniqueName);
            saved=true;
        }catch(...){note=L"Could not save. Check storage and use MPEG-TS or a clear HTTPS media playlist.";}
        if(id==transfer)pendingRecordingRead=nullptr;
        if(part&&!saved)try{co_await part.DeleteAsync(StorageDeleteOption::PermanentDelete);}catch(...){}
        if(id==transfer) {
            copying=false;
            clear(note);
            button(L"‹  Back",[this]{cancelCopy();}).Focus(FocusState::Programmatic);
            if(saved)button(L"On this Xbox",[this]{channels.clear();downloads();});
        }
    }
