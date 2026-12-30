// SPDX-License-Identifier: GPL-3.0-or-later
    ToggleSwitch neural;
    StorageFile local{nullptr};
    std::shared_ptr<embedded::Decoder> decoder;
    S lastPath;
    void releaseDecoder() {
        if(decoder) {
            decoder->input.stopped=true;
            // While open is running the worker still owns the decoder fields.
            if (!playing) {decoder.reset();return;}
            lastPath=decoder->fel ?
                L"Last embedded playback   •   "+std::to_wstring(decoder->enhanced.load())+L" FEL pictures reconstructed":
                L"Last embedded playback   •   "+std::to_wstring(decoder->generated.load())+L" neural midpoints";
            decoder.reset();
        }
    }
    void systemSource() {
        if(local)start(Windows::Media::Core::MediaSource::CreateFromStorageFile(local));
        else start(Windows::Media::Core::MediaSource::CreateFromUri(Uri(converted?links.fallback:links.original)));
    }
    fire_and_forget stream() {
        releaseDecoder();
        auto id=++generation;
        bool automaticFel=automatic.IsOn()&&probe().hdr;
        bool smooth=neural.IsOn();
        auto info=links.info;
        // Probe unclassified local files and direct URLs as well as server-tagged Profile 7.
        bool candidate=local||current.id.empty()||info.profile==7||(!info.profile&&info.hevc);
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
                d->open(automaticFel,smooth);
                opened=true;
            } catch (...) {}
            co_await ui;
            if(id!=generation){d->input.stopped=true;if(decoder==d)decoder.reset();co_return;}
            if(opened)try {
                auto source=embedded::Decoder::create(d);
                if(d->fel) {
                    links.info.profile=7;links.info.transfer=Transfer::pq;
                    links.info.width=d->width;links.info.height=d->height;
                }
                start(source);co_return;
            }catch(...) {}
            decoder.reset();
        }
        try {systemSource();}catch(...){stop(true);}
    }
    void recoverDecoder() {
        auto ticks=position();
        if(ticks>0)current.ticks=ticks;
        timer.Stop();releaseDecoder();
        try {systemSource();}catch(...){stop(true);}
    }
