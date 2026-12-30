// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <curl/curl.h>
#include <stdatomic.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <strings.h>
#include "xmlread.h"

enum { POD_CAP=200, POD_FEED=2*1024*1024, POD_FILE=512*1024*1024 };
typedef struct {
    char title[256], url[2048];
    const char *extension;
} PodEntry;

static const char *podExtension(const char *url) {
    static const char *const formats[]={".mp3",".m4a",".m4b",".ogg",".opus",".flac",".aac",".wav"};
    size_t n=strcspn(url,"?");
    for(size_t i=0;i<sizeof formats/sizeof *formats;++i) {
        size_t k=strlen(formats[i]);
        if(n>k && !strncasecmp(url+n-k,formats[i],k))return formats[i];
    }
    return NULL;
}

// Resolve against the feed without borrowing a library session or its credentials.
static bool podUrl(const char *base,const char *ref,char out[2048]) {
    if(!ref || !*ref || strpbrk(ref,"#\\") || !strncmp(ref,"//",2))return false;
    for(const unsigned char *p=(const unsigned char *)ref;*p;++p)if(*p<=32 || *p==127)return false;
    CURLU *u=curl_url();
    char *url=NULL;
    bool ok=u && (!base || !curl_url_set(u,CURLUPART_URL,base,CURLU_DISALLOW_USER)) &&
        !curl_url_set(u,CURLUPART_URL,ref,CURLU_DISALLOW_USER) &&
        !curl_url_get(u,CURLUPART_URL,&url,0) && !strncasecmp(url,"https://",8) && strlen(url)<2048;
    if(ok)strcpy(out,url);
    curl_free(url);
    curl_url_cleanup(u);
    return ok;
}

static int podParse(const char *base,const char *body,size_t size,PodEntry *out) {
    if(!size || size>POD_FEED || memchr(body,0,size))return 0;
    XmlReader r;
    XmlToken token;
    xmlBegin(&r,body,size);
    int count=0,depth=0;
    bool item=false,title=false,atom=false,channel=false;
    int item_depth=3;
    while(count<POD_CAP && (token=xmlNext(&r))!=XML_END) {
        PodEntry *e=&out[count];
        if(token==XML_OPEN) {
            if(++depth>40)return 0;
            if(depth==1) {
                atom=!strcmp(r.name,"feed");
                if(!atom && strcmp(r.name,"rss"))return 0;
                item_depth=atom?2:3;
            }
            if(depth==2&&!atom)channel=!strcmp(r.name,"channel");
            if(depth==item_depth && (atom||channel) && !strcmp(r.name,atom?"entry":"item")) {
                item=true;
                *e=(PodEntry){0};
            }
            if(!item || depth!=item_depth+1)continue;
            title=!strcmp(r.name,"title");
            if(!strcmp(r.name,atom?"link":"enclosure") && !e->extension) {
                char ref[2049],type[96],rel[32];
                if(atom && (!xmlAttr(&r,"rel",rel,sizeof rel) || strcmp(rel,"enclosure")))continue;
                if(!xmlAttr(&r,atom?"href":"url",ref,sizeof ref) || strlen(ref)>=2048 ||
                   (xmlAttr(&r,"type",type,sizeof type) && strncasecmp(type,"audio/",6)) ||
                   !podUrl(base,ref,e->url))continue;
                e->extension=podExtension(e->url);
                if(!e->extension) {
                    if(!strcasecmp(type,"audio/mpeg"))e->extension=".mp3";
                    if(!strcasecmp(type,"audio/mp4"))e->extension=".m4a";
                }
            }
        } else if(token==XML_TEXT && title) {
            xmlTextAppend(&r,e->title,sizeof e->title,strlen(e->title));
        } else if(token==XML_CLOSE) {
            if(depth==item_depth+1)title=false;
            if(depth==item_depth && item) {
                if(e->extension && !strcmp(r.name,atom?"entry":"item")) {
                    for(char *p=e->title;*p;++p)if((unsigned char)*p<32)*p=' ';
                    if(!*e->title)snprintf(e->title,sizeof e->title,"Episode %d",count+1);
                    ++count;
                }
                item=false;
            }
            if(--depth<0)return 0;
        }
    }
    return count;
}

typedef struct {
    atomic_bool stop;
    atomic_uint bytes;
    FILE *file;
    char *body;
    unsigned limit;
} PodTransfer;
static size_t podWrite(char *data,size_t n,size_t k,void *user) {
    PodTransfer *t=user;
    unsigned at=t->bytes;
    if(t->stop || !n || k>(t->limit-at)/n)return 0;
    size_t size=n*k;
    if(t->file) {
        if(fwrite(data,1,size,t->file)!=size)return 0;
    } else memcpy(t->body+at,data,size);
    t->bytes=at+(unsigned)size;
    return size;
}
static int podProgress(void *user,curl_off_t total,curl_off_t now,curl_off_t up,curl_off_t sent) {
    (void)now;(void)up;(void)sent;
    PodTransfer *t=user;
    return t->stop || total>t->limit;
}
static bool podGet(PodTransfer *t,const char *url) {
    CURL *c=curl_easy_init();
    if(!c)return false;
    long status=0;
    char *type=NULL;
    curl_easy_setopt(c,CURLOPT_URL,url);
    curl_easy_setopt(c,CURLOPT_PROXY,"");
    curl_easy_setopt(c,CURLOPT_NOSIGNAL,1L);
    curl_easy_setopt(c,CURLOPT_DISALLOW_USERNAME_IN_URL,1L);
    curl_easy_setopt(c,CURLOPT_USERAGENT,"Pleazyng-Switch2/1");
    curl_easy_setopt(c,CURLOPT_CONNECTTIMEOUT,8L);
    curl_easy_setopt(c,CURLOPT_TIMEOUT,t->file?1800L:20L);
    curl_easy_setopt(c,CURLOPT_LOW_SPEED_TIME,15L);
    curl_easy_setopt(c,CURLOPT_LOW_SPEED_LIMIT,512L);
    curl_easy_setopt(c,CURLOPT_MAXFILESIZE_LARGE,(curl_off_t)t->limit);
    curl_easy_setopt(c,CURLOPT_WRITEFUNCTION,podWrite);
    curl_easy_setopt(c,CURLOPT_WRITEDATA,t);
    curl_easy_setopt(c,CURLOPT_XFERINFOFUNCTION,podProgress);
    curl_easy_setopt(c,CURLOPT_XFERINFODATA,t);
    curl_easy_setopt(c,CURLOPT_NOPROGRESS,0L);
    // Only enclosure downloads can follow redirects. Feed-relative paths
    // always use the address the listener supplied.
    if(t->file) {
#if LIBCURL_VERSION_NUM >= 0x075500
        if(!curl_easy_setopt(c,CURLOPT_REDIR_PROTOCOLS_STR,"https"))
#else
        if(!curl_easy_setopt(c,CURLOPT_REDIR_PROTOCOLS,(long)CURLPROTO_HTTPS))
#endif
            curl_easy_setopt(c,CURLOPT_FOLLOWLOCATION,1L);
        curl_easy_setopt(c,CURLOPT_MAXREDIRS,4L);
    }
#ifdef PLZ_POD_TEST
    curl_easy_setopt(c,CURLOPT_CAINFO,getenv("PLZ_TEST_CA"));
#endif
    bool ok=curl_easy_perform(c)==CURLE_OK &&
        !curl_easy_getinfo(c,CURLINFO_RESPONSE_CODE,&status) && status==200 && t->bytes && !t->stop;
    if(ok && t->file && !curl_easy_getinfo(c,CURLINFO_CONTENT_TYPE,&type) && type)
        ok=!strncasecmp(type,"audio/",6) || !strncasecmp(type,"application/octet-stream",24);
    curl_easy_cleanup(c);
    return ok;
}
