// SPDX-License-Identifier: GPL-3.0-or-later
// Included inside App. Publish only complete files. No URL, token or provider
// authorization is kept with a download. The user chooses each file explicitly.
    bool copying{},pickingDownloads{};
    uint64_t transfer{};
    void cancelCopy() {
        ++transfer;copying=false;
        stopRecordingRead();
        if(!channels.empty())listChannels(0);else if(history.empty())home();else browse(history.back(),false);
    }
    void playCopy(StorageFile file) {
        current={L"",S(file.DisplayName()),L""};links={};converted=false;local=file;stream();
    }
    fire_and_forget downloads() {
        auto id=++generation;
        pairing=true;clear(L"On this Xbox");
        pickingDownloads=picking;
        button(L"‹  Back",[this]{if(picking)refreshHome();else home();}).Focus(FocusState::Programmatic);
        button(picking?L"Return to single playback":L"Select downloads for multiview",[this]{
            picking=!picking;downloads();
        });
        if(picking) {
            button(L"Start multiview",[this]{openGrid();});
            button(L"Clear panes",[this]{tiles.clear();status.Text(L"Selection cleared.");});
        }
        append(label(L"Downloads are available to anyone using this app on this Xbox account, even after disconnecting a library.",18));
        try {
            auto folder=co_await ApplicationData::Current().LocalFolder().CreateFolderAsync(L"Offline",CreationCollisionOption::OpenIfExists);
            auto files=co_await folder.GetFilesAsync();
            if(id!=generation)co_return;
            if(!files.Size())append(label(L"Choose Download from an eligible library title or save a direct media URL.",20));
            for(auto const& file:files) {
                if(picking) {
                    if(tileFile(lower(S(file.FileType()))))
                        button(L"Add   •   "+S(file.DisplayName()),[this,file]{addFileTile(file);});
                    continue;
                }
                button(L"Play   •   "+S(file.DisplayName()),[this,file]{playCopy(file);});
                button(L"Remove   •   "+S(file.DisplayName()),[this,file]{
                    clear(L"Remove "+S(file.DisplayName())+L" from this Xbox?");
                    button(L"Keep it",[this]{downloads();}).Focus(FocusState::Programmatic);
                    button(L"Remove download",[this,file]{removeCopy(file);});
                });
            }
        }catch(...){if(id==generation)status.Text(L"Cannot open downloads.");}
    }
    fire_and_forget removeCopy(StorageFile file) {
        auto id=++generation;
        try {
            co_await file.DeleteAsync(StorageDeleteOption::PermanentDelete);
            if(id==generation)downloads();
        }catch(...){if(id==generation)status.Text(L"Cannot remove this download.");}
    }
    static bool offlineType(S ext) {
        for(auto supported:{L".mkv",L".mp4",L".mov",L".webm",L".m4v",L".ts",L".mp3",L".flac",L".wav",L".m4a"})
            if(ext==supported)return true;
        return false;
    }
    void confirmCopy(Entry e,S direct={}) {
        if(copying)return;
        if(!offlineType(e.extension)){status.Text(L"Choose a direct video or audio file with a supported extension.");return;}
        ++generation;pairing=true;
        clear(L"Download for offline playback?");
        append(label(L"This copy will remain available on the Xbox account after library sign-out. Leave this screen open until the transfer finishes."));
        button(L"Cancel",[this]{cancelCopy();}).Focus(FocusState::Programmatic);
        button(L"Save on this Xbox",[this,e,direct]{download(e,direct);});
    }
    fire_and_forget download(Entry e,S direct) {
        if(copying)co_return;
        copying=true;
        auto id=++transfer;
        StorageFile partial{nullptr};
        bool complete=false;
        try {
            clear(L"Starting download…");
            button(L"Cancel download",[this]{cancelCopy();}).Focus(FocusState::Programmatic);
            S source=direct.empty()?origin+L"/Items/"+encode(e.id)+L"/Download":direct;
            HttpRequestMessage msg(HttpMethod::Get(),Uri(source));
            if(direct.empty())msg.Headers().Insert(L"X-Emby-Token",token);
            auto response=co_await client.SendRequestAsync(msg,HttpCompletionOption::ResponseHeadersRead);
            response.EnsureSuccessStatusCode();
            auto headers=response.Content().Headers();
            auto length=headers.ContentLength();
            if(id!=transfer || response.StatusCode()!=HttpStatusCode::Ok || !length || !length.Value() ||
               (headers.ContentType() && S(headers.ContentType().MediaType()).starts_with(L"text/")))throw hresult_invalid_argument();
            auto size=length.Value();
            auto folder=co_await ApplicationData::Current().LocalFolder().CreateFolderAsync(L"Offline",CreationCollisionOption::OpenIfExists);
            auto space=co_await folder.Properties().RetrievePropertiesAsync(single_threaded_vector<hstring>({L"System.FreeSpace"}));
            if(space.HasKey(L"System.FreeSpace")) {
                auto freeBytes=unbox_value_or<uint64_t>(space.Lookup(L"System.FreeSpace"),0);
                if(freeBytes<(256u<<20)||size>freeBytes-(256u<<20))throw hresult_out_of_bounds();
            }
            if(id!=transfer)throw hresult_canceled();
            partial=co_await ApplicationData::Current().TemporaryFolder().CreateFileAsync(L"Pleazyng.part",CreationCollisionOption::GenerateUniqueName);
            {
                using namespace Windows::Storage::Streams;
                auto input=co_await response.Content().ReadAsInputStreamAsync();
                auto output=co_await partial.OpenAsync(FileAccessMode::ReadWrite);
                uint64_t done=0;
                uint64_t last=0;
                while(done<size) {
                    if(id!=transfer)throw hresult_canceled();
                    auto chunk=co_await input.ReadAsync(Buffer(262144),262144,InputStreamOptions::Partial);
                    if(!chunk.Length()||chunk.Length()>size-done)throw hresult_invalid_argument();
                    auto wrote=co_await output.WriteAsync(chunk);
                    if(wrote!=chunk.Length())throw hresult_error(E_FAIL);
                    done+=wrote;
                    if(id==transfer&&(done-last>=(4u<<20)||!last)) {
                        last=done;
                        status.Text(L"Downloading   •   "+std::to_wstring(done>>20)+L" / "+std::to_wstring(size>>20)+L" MiB");
                    }
                }
                if(!(co_await output.FlushAsync()))throw hresult_error(E_FAIL);
                output.Close();
            }
            if(id!=transfer)throw hresult_canceled();
            S name=e.title.substr(0,96);
            for(auto &c:name)if(c<32||wcschr(L"<>:\"/\\|?*",c))c=L'_';
            if(name.empty())name=L"Offline media";
            co_await partial.MoveAsync(folder,name+e.extension,NameCollisionOption::GenerateUniqueName);
            complete=true;
        }catch(...){}
        if(partial&&!complete)try {co_await partial.DeleteAsync(StorageDeleteOption::PermanentDelete);}catch(...){}
        if(id==transfer) {
            copying=false;
            status.Text(complete?L"Saved to On this Xbox.":L"Download failed. Check access, file length and free space.");
            clear(S(status.Text()));
            button(L"‹  Back",[this]{cancelCopy();}).Focus(FocusState::Programmatic);
        }
    }
