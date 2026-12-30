// SPDX-License-Identifier: GPL-3.0-or-later
    ToggleSwitch neural;
    StorageFile local{nullptr};
    std::shared_ptr<embedded::Decoder> decoder;
    S lastPath;
    hstring report;
    fire_and_forget saveReport() {
        if(report.empty())co_return;
        auto data=report;
        auto id=generation;
        try {
            auto folder=ApplicationData::Current().LocalFolder();
            auto file=co_await folder.CreateFileAsync(L"last-playback.json",CreationCollisionOption::ReplaceExisting);
            co_await FileIO::WriteTextAsync(file,data);
            if(id==generation)status.Text(L"Saved LocalState / last-playback.json");
        }catch(...) {
            if(id==generation)status.Text(L"Could not save playback report.");
        }
    }
    void releaseDecoder(bool failed=false) {
        if(decoder) {
            decoder->input.stopped=true;
            // While open is running the worker still owns the decoder fields.
            if (!playing) {decoder.reset();return;}
            try {
                JsonObject data;
                data.Insert(L"platform",JsonValue::CreateStringValue(L"xbox"));
                auto count=[&](const wchar_t *name,unsigned n){data.Insert(name,JsonValue::CreateNumberValue(n));};
                count(L"schema",1);count(L"width",decoder->width);count(L"height",decoder->height);
                count(L"profile",decoder->profile);count(L"error",failed?1u:0u);
                count(L"fel",decoder->enhanced.load());count(L"rpuOnly",decoder->mapped.load());
                count(L"midpoints",decoder->generated.load());count(L"gpu",decoder->onGpu.load());
                count(L"d3d11va",decoder->decodedOnDevice.load());
                count(L"overBudget",decoder->missed.load());count(L"peakUs",decoder->maximumUs.load());
                count(L"sourceFrames",decoder->delivered.load());
                report=data.Stringify();
            }catch(...) {report.clear();}
            lastPath=L"Last embedded playback   •   "+std::to_wstring(decoder->delivered.load())+
                L" source frames   •   "+std::to_wstring(decoder->missed.load())+L" over budget   •   "+
                std::to_wstring(decoder->maximumUs.load()/1000)+L" ms peak\n"+
                std::to_wstring(decoder->enhanced.load())+L" FEL   •   "+
                std::to_wstring(decoder->mapped.load())+L" RPU only   •   "+
                std::to_wstring(decoder->decodedOnDevice.load())+L" D3D11VA frames   •   "+
                std::to_wstring(decoder->onGpu.load())+L" GPU conversions   •   "+
                std::to_wstring(decoder->generated.load())+L" neural midpoints";
            decoder.reset();
        }
    }
    void systemSource() {
        // A Profile 5 image has no independent HDR10 or SDR base.
        if(links.info.profile==5&&!converted){
            if(links.fallback.empty()){stop(true);return;}
            converted=true;
        }
        if(local)start(Windows::Media::Core::MediaSource::CreateFromStorageFile(local));
        else start(Windows::Media::Core::MediaSource::CreateFromUri(Uri(converted?links.fallback:links.original)));
    }
    fire_and_forget stream(bool accelerate=true) {
        releaseDecoder();
        auto id=++generation;
        bool automaticFel=automatic.IsOn()&&probe().hdr;
        bool smooth=neural.IsOn();
        auto info=links.info;
        // Probe unclassified local files and direct URLs as well as server-tagged Profile 7.
        bool candidate=local||current.id.empty()||info.profile==5||info.profile==7||(info.profile==8&&info.compatibility==1)||(!info.profile&&info.hevc);
        if(!converted&&!info.audio&&current.type!=L"tvchannel"&&
           ((automaticFel&&candidate)||smooth)&&
           (local||lower(links.original).find(L".m3u8")==S::npos)) {
            auto d=std::make_shared<embedded::Decoder>();
            decoder=d;
            status.Text(L"Checking enhancement and motion support…");
            auto file=local;
            auto address=links.original;
            auto net=client;
            apartment_context ui;
            bool opened=false;
            try {
                co_await resume_background();
                if(file)d->input.file=file.OpenAsync(FileAccessMode::Read).get();
                else {d->input.client=net;d->input.url=address;}
                d->open(automaticFel,smooth,accelerate);
                opened=true;
            } catch (...) {}
            co_await ui;
            if(id!=generation){d->input.stopped=true;if(decoder==d)decoder.reset();co_return;}
            if(d->profile==5)links.info.profile=5;
            if(opened)try {
                auto source=embedded::Decoder::create(d);
                if(d->profile) {
                    links.info.profile=d->profile;links.info.transfer=Transfer::pq;
                    links.info.width=d->width;links.info.height=d->height;
                }
                start(source);co_return;
            }catch(...) {}
            decoder.reset();
        }
        try {systemSource();}catch(...){stop(true);}
    }
    void recoverDecoder(bool trySoftware=true) {
        auto ticks=position();
        if(ticks>0)current.ticks=ticks;
        bool retry=trySoftware&&decoder&&decoder->usedDevice;
        timer.Stop();releaseDecoder(true);
        if(retry) {
            status.Text(L"Retrying enhancement with software decode…");
            stream(false);return;
        }
        try {systemSource();}catch(...){stop(true);}
    }
