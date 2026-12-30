// SPDX-License-Identifier: GPL-3.0-or-later
// Track descriptors are built before the MediaPlaybackItem. The demuxer
// appends text cues during playback, including after a backwards seek.
struct TrackLabel {
    static hstring tag(AVStream *stream,const char *key) {
        auto entry=av_dict_get(stream->metadata,key,nullptr,0);
        if(!entry || !entry->value || strlen(entry->value)>256)return {};
        try{return to_hstring(entry->value);}catch(...){return {};}
    }
    static hstring language(AVStream *st) {
        auto value=tag(st,"language");
        if(value.empty()||value.size()>32)return L"und";
        for(auto c:value)if(!(c==L'-'||(c>=L'A'&&c<=L'Z')||(c>=L'a'&&c<=L'z')))return L"und";
        return value;
    }
    static hstring name(AVStream *st) {
        auto title=tag(st,"title");
        if(title.empty())title=to_hstring(avcodec_get_name(st->codecpar->codec_id));
        return to_hstring(st->index+1)+L" • "+language(st)+L" • "+title;
    }
};
struct AudioChoice {
    int index;
    AudioStreamDescriptor descriptor{nullptr};
    explicit AudioChoice(AVStream *st):index(st->index),
        descriptor(AudioEncodingProperties::CreatePcm(48000,2,16)) {
        descriptor.Name(TrackLabel::name(st));
        try{descriptor.Language(TrackLabel::language(st));}catch(hresult_error const&){}
    }
};

struct CaptionTrack {
    int index;
    AVCodecID format;
    TimedMetadataTrack track{nullptr};
    struct Entry {int64_t pts;int64_t pos;TimedTextCue cue;};
    std::deque<Entry> recent;
    static bool supports(AVCodecID format) {
        return format==AV_CODEC_ID_SUBRIP || format==AV_CODEC_ID_WEBVTT ||
               format==AV_CODEC_ID_MOV_TEXT || format==AV_CODEC_ID_TEXT;
    }
    explicit CaptionTrack(AVStream *st):index(st->index),format(st->codecpar->codec_id),
        track(L"embedded-"+to_hstring(st->index),TrackLabel::language(st),TimedMetadataKind::Subtitle) {
        track.Label(TrackLabel::name(st));
    }
    void add(AVPacket *packet,AVRational timebase,int64_t origin,int64_t duration) {
        if(!packet->data||packet->size<=0||packet->size>8192||
           packet->pts==AV_NOPTS_VALUE||packet->duration<=0)return;
        for(auto const& old:recent)if(old.pts==packet->pts&&old.pos==packet->pos)return;
        auto ticksAt=av_rescale_q(packet->pts,timebase,ticks);
        if(ticksAt<origin || ticksAt>=origin+duration)return;
        auto start=ticksAt-origin;
        auto length=std::min(duration-start,av_rescale_q(packet->duration,timebase,ticks));
        if(length<=0)return;
        auto p=packet->data;int n=packet->size;
        if(format==AV_CODEC_ID_MOV_TEXT) {
            if(n<2)return;
            int bytes=(p[0]<<8)+p[1];
            if(bytes>n-2)return;
            p+=2;n=bytes;
        }
        if(!n||memchr(p,0,n))return;
        TimedTextCue cue;
        cue.StartTime(TimeSpan{start});cue.Duration(TimeSpan{length});
        std::string text(reinterpret_cast<const char*>(p),n);
        // Display plain UTF-8 only. Never interpret markup or execute links.
        size_t at=0;
        while(at<text.size() && cue.Lines().Size()<12) {
            auto end=text.find('\n',at);
            auto value=text.substr(at,end-at);
            if(!value.empty()&&value.back()=='\r')value.pop_back();
            if(!value.empty()) {
                TimedTextLine line;
                line.Text(to_hstring(value));cue.Lines().Append(line);
            }
            if(end==std::string::npos)break;
            at=end+1;
        }
        if(!cue.Lines().Size())return;
        if(recent.size()>=128) {
            track.RemoveCue(recent.front().cue);
            recent.pop_front();
        }
        track.AddCue(cue);
        recent.push_back({packet->pts,packet->pos,cue});
    }
};
