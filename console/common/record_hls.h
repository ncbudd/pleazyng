// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
// One clear, continuous MPEG-TS rendition. Never carry cookies, keys or
// authorization from a playlist into a child request. Reject unknown EXT-X
// features instead of treating maps, gaps or byte ranges as whole segments.
#include <stdint.h>
#include <string.h>
#include "record_ts.h"

#define PLZ_HLS_LIST (256u*1024)
#define PLZ_HLS_PART (16u*1024*1024)
#define PLZ_HLS_URL 4096
typedef struct {
    uint64_t next, duration;
    int started;
} PlzHlsCursor;
typedef struct {
    uint64_t sequence;
    int ended;
    unsigned target,count,first;
    struct {const char *url; unsigned ms;} part[2048];
} PlzPlaylist;

static inline int plz_hls_url(const char *url) {
    const char *end=url+strcspn(url,"?#");
    return end-url>=5 && !memcmp(end-5,".m3u8",5);
}
static inline int plz_hls_number(const char **src,uint64_t *value) {
    const char *p=*src;
    uint64_t n=0;
    if(*p<'0'||*p>'9')return 0;
    while(*p>='0'&&*p<='9'){
        unsigned d=(unsigned)(*p++-'0');
        if(n>(UINT64_MAX-d)/10)return 0;
        n=n*10+d;
    }
    *value=n;*src=p;
    return 1;
}
static inline int plz_hls_path(const char *base,const char *ref,char *dest) {
    if(strncmp(base,"https://",8)||!ref[0])return 0;
    const char *path=strchr(base+8,'/');
    if(!path||path==base+8||strcspn(base+8,"@?#\\ \t\r\n")<(size_t)(path-base-8))return 0;
    const char *end=path+strcspn(path,"?#");
    while(end>path&&end[-1]!='/')--end;
    if(!strncmp(ref,"https://",8)){
        if(strncmp(base,ref,(size_t)(path-base))||ref[path-base]!='/')return 0;
        ref+=path-base;
    }
    if(*ref=='/')end=path;
    if(!strncmp(ref,"//",2)||!strncmp(ref,"../",3)||strstr(ref,"/../")||
       strpbrk(ref,"\\:@?#%"))return 0;
    size_t len=strlen(ref),prefix=(size_t)(end-base);
    if(len<4||strcmp(ref+len-3,".ts")||prefix+len>=PLZ_HLS_URL)return 0;
    for(size_t i=0;i<len;i++)if((unsigned char)ref[i]<=32||(unsigned char)ref[i]>=127)return 0;
    memcpy(dest,base,prefix);memcpy(dest+prefix,ref,len+1);
    return 1;
}
// In-place parser. The caller supplies a writable trailing NUL.
static inline int plz_hls_parse(PlzPlaylist *list,char *text,size_t size,const PlzHlsCursor *cursor) {
    if(!size||size>PLZ_HLS_LIST||text[size]||memchr(text,0,size))return 0;
    memset(list,0,sizeof *list);
    int header=0,seq=0;
    unsigned ms=0;
    for(char *line=text;line&&*line;) {
        char *next=strchr(line,'\n');
        if(next)*next++=0;
        size_t n=strlen(line);
        if(n&&line[n-1]=='\r')line[--n]=0;
        if(strchr(line,'\r'))return 0;
        if(!header) {
            if(strcmp(line,"#EXTM3U"))return 0;
            header=1;
        } else if(!n) { /* blank line */ }
        else if(list->ended)return 0;
        else if(!strncmp(line,"#EXT-X-MEDIA-SEQUENCE:",22)){
            const char *p=line+22;
            if(seq||list->count||ms||!plz_hls_number(&p,&list->sequence)||*p)return 0;
            seq=1;
        } else if(!strncmp(line,"#EXT-X-TARGETDURATION:",22)){
            const char *p=line+22;uint64_t d;
            if(list->target||!plz_hls_number(&p,&d)||*p||!d||d>60)return 0;
            list->target=(unsigned)d;
        } else if(!strncmp(line,"#EXTINF:",8)){
            const char *p=line+8;uint64_t d;
            if(ms||!plz_hls_number(&p,&d)||d>60)return 0;
            ms=(unsigned)d*1000;
            if(*p=='.'){
                ++p;
                if(*p<'0'||*p>'9')return 0;
                // Reserve a whole millisecond for any remaining fraction.
                // Rounding down can admit a segment past the timer boundary.
                unsigned extra=0;
                for(unsigned weight=100;*p>='0'&&*p<='9';weight/=10){
                    unsigned digit=(unsigned)(*p++-'0');
                    if(weight)ms+=digit*weight;
                    else if(digit)extra=1;
                }
                ms+=extra;
            }
            if(*p!=','||!ms||ms>60000)return 0;
        } else if(!strcmp(line,"#EXT-X-ENDLIST"))list->ended=1;
        else if(!strncmp(line,"#EXT-X-VERSION:",15)||!strncmp(line,"#EXT-X-PROGRAM-DATE-TIME:",25)||
                !strcmp(line,"#EXT-X-PLAYLIST-TYPE:EVENT")||!strcmp(line,"#EXT-X-PLAYLIST-TYPE:VOD")||
                !strcmp(line,"#EXT-X-INDEPENDENT-SEGMENTS")){ /* informational */ }
        else if(!strncmp(line,"#EXT",4))return 0;
        else if(*line!='#'){
            if(!ms||list->count>=2048)return 0;
            list->part[list->count].url=line;
            list->part[list->count++].ms=ms;ms=0;
        }
        line=next;
    }
    if(!list->count||ms||!list->target||list->sequence>UINT64_MAX-list->count)return 0;
    if(cursor->started){
        if(cursor->next<list->sequence||cursor->next>list->sequence+list->count)return 0;
        list->first=(unsigned)(cursor->next-list->sequence);
    } else if(!list->ended&&list->count>3)list->first=list->count-3;
    return 1;
}
static inline int plz_hls_segment(const uint8_t *data,size_t size) {
    if(!size||size>PLZ_HLS_PART||size%188)return 0;
    for(size_t i=0;i<size;i+=188)if(!plz_ts_valid(data+i))return 0;
    return 1;
}
// A finite playlist may download much faster than playback. Do not fetch a
// segment that would carry the saved media beyond the requested window.
static inline int plz_hls_fits(const PlzHlsCursor *c,const PlzPlaylist *list,unsigned i,unsigned seconds) {
    uint64_t budget=(uint64_t)seconds*1000;
    return i<list->count && c->duration<budget && list->part[i].ms<=budget-c->duration;
}
static inline void plz_hls_advance(PlzHlsCursor *c,const PlzPlaylist *list,unsigned i) {
    c->started=1;c->next=list->sequence+i+1;c->duration+=list->part[i].ms;
}
