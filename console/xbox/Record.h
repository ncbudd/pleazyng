// SPDX-License-Identifier: GPL-3.0-or-later
// Included in App. Local recordings remain on this account after sign-out.
    bool finishRecording{};
    void recordOptions(S title,S address) {
        ++generation;pairing=true;
        clear(L"Record live TV   •   "+title);
        button(L"‹  Back",[this]{cancelCopy();}).Focus(FocusState::Programmatic);
        append(label(L"Direct MPEG-TS streams only. Stay on this screen and keep the Xbox awake. Up to 4095 MiB per file. Recordings stay in On this Xbox after signing out."));
        for(unsigned minutes:{15,30,60,90,120,180,240}) {
            button(std::to_wstring(minutes)+L" minutes",[this,title,address,minutes]{capture(title,address,minutes);});
        }
    }
    fire_and_forget capture(S name,S url,unsigned minutes) {
        if(copying)co_return;
        copying=true;finishRecording=false;
        auto id=++transfer;
        StorageFile part{nullptr};
        bool saved=false;
        S note=L"Could not record. Check storage and use a direct MPEG-TS stream.";
        try {
            using namespace Windows::Storage::Streams;
            using namespace std::chrono;
            clear(L"Connecting to live TV…");
            button(L"Finish and save",[this,id]{if(id==transfer){finishRecording=true;status.Text(L"Finishing…");}}).Focus(FocusState::Programmatic);
            button(L"Discard recording",[this]{cancelCopy();});
            HttpRequestMessage req(HttpMethod::Get(),Uri(url));
            auto response=co_await client.SendRequestAsync(req,HttpCompletionOption::ResponseHeadersRead);
            if(id!=transfer || response.StatusCode()!=HttpStatusCode::Ok)throw hresult_invalid_argument();
            auto input=co_await response.Content().ReadAsInputStreamAsync();
            auto folder=co_await ApplicationData::Current().LocalFolder().CreateFolderAsync(L"Offline",CreationCollisionOption::OpenIfExists);
            part=co_await ApplicationData::Current().TemporaryFolder().CreateFileAsync(L"Recording.part",CreationCollisionOption::GenerateUniqueName);
            auto output=co_await part.OpenAsync(FileAccessMode::ReadWrite);
            PlzTs ts{};
            Buffer block(PLZ_TS_CHUNK),aligned(PLZ_TS_CHUNK+187);
            auto start=steady_clock::now();
            auto deadline=start+std::chrono::minutes(minutes);
            uint64_t check=0;
            note=L"Recording saved to On this Xbox.";
            while(id==transfer&&!finishRecording&&steady_clock::now()<deadline) {
                if(ts.bytes>=check) {
                    auto space=co_await folder.Properties().RetrievePropertiesAsync(single_threaded_vector<hstring>({L"System.FreeSpace"}));
                    if(space.HasKey(L"System.FreeSpace")&&unbox_value_or<uint64_t>(space.Lookup(L"System.FreeSpace"),0)<(256u<<20)){
                        note=L"Saved early because storage is low.";break;
                    }
                    check=ts.bytes+(8u<<20);
                    if(id==transfer)status.Text(L"Recording   •   "+std::to_wstring(ts.bytes>>20)+L" MiB   /   "+std::to_wstring(minutes)+L" min limit");
                }
                if(id!=transfer||finishRecording)break;
                auto chunk=co_await input.ReadAsync(block,PLZ_TS_CHUNK,InputStreamOptions::Partial);
                if(!chunk.Length()){note=L"Stream ended. Saved the available recording.";break;}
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
        }catch(...){note=L"Could not save. Check storage and use a direct MPEG-TS stream.";}
        if(part&&!saved)try{co_await part.DeleteAsync(StorageDeleteOption::PermanentDelete);}catch(...){}
        if(id==transfer) {
            copying=false;
            clear(note);
            button(L"‹  Back",[this]{cancelCopy();}).Focus(FocusState::Programmatic);
            if(saved)button(L"On this Xbox",[this]{channels.clear();downloads();});
        }
    }
