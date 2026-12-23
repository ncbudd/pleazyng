// SPDX-License-Identifier: GPL-3.0-or-later
// Optional, anonymous live service check. Use the packaged provider on the
// host, substituting libcurl for console transport. Never print the PIN,
// polling URL, headers, response body or the generated client identifier.
#include <assert.h>
#include <curl/curl.h>
#include "provider_plex.c"

int evo_net_callback_error(void){return 0;}
void evo_provider_item_clear(evo_provider_item_t *it){memset(it,0,sizeof *it);}
void evo_provider_stream_choice_clear(evo_stream_choice_t *v){memset(v,0,sizeof *v);}
void evo_provider_set_enabled(const char *id,int enabled){}
int evo_provider_row_limit(void){return 24;}
const char *evo_data_path(const char *name){return name;}

static int valid,waiting;
static size_t len;
static char payload[16384];
static size_t writer(char *buf,size_t size,size_t nmemb,void *user){
    if(!size || nmemb>(sizeof(payload)-len-1)/size)return 0;
    size_t n=size*nmemb;
    memcpy(payload+len,buf,n);len+=n;payload[len]=0;
    return n;
}

int evo_net_request_async(const char *method,const char *url,const char *post,const char **headers,
                          int n,evo_net_cb cb,void *user){
    const char *pins="https://plex.tv/api/v2/pins";
    if(strncmp(url,pins,strlen(pins)))return -1;
    if(post ? strcmp(method,"POST") || strcmp(url,pins) :
              strcmp(method,"GET") || url[strlen(pins)]!='/')return -1;
    CURL *h=curl_easy_init();
    if(!h)return -1;
    len=0;
    struct curl_slist *hdr=NULL;
    for(int i=0;i<n;++i){
        if(!strcmp(headers[i],"X-Pleazyng-Private: 1"))continue;
        struct curl_slist *next=curl_slist_append(hdr,headers[i]);
        if(!next){curl_slist_free_all(hdr);curl_easy_cleanup(h);return -1;}
        hdr=next;
    }
    curl_easy_setopt(h,CURLOPT_URL,url);
    curl_easy_setopt(h,CURLOPT_HTTPHEADER,hdr);
    curl_easy_setopt(h,CURLOPT_WRITEFUNCTION,writer);
    if(getenv("SSL_CERT_FILE"))curl_easy_setopt(h,CURLOPT_CAINFO,getenv("SSL_CERT_FILE"));
    curl_easy_setopt(h,CURLOPT_TIMEOUT,20L);
    if(post)curl_easy_setopt(h,CURLOPT_POSTFIELDS,post);
    CURLcode res=curl_easy_perform(h);
    long code=0;curl_easy_getinfo(h,CURLINFO_RESPONSE_CODE,&code);
    printf("Plex %s HTTP %ld, transport %d\n",method,code,(int)res);
    curl_slist_free_all(hdr);curl_easy_cleanup(h);
    cb(res==0 && code>=200 && code<300,code,payload,len,user);
    memset(payload,0,sizeof(payload));
    return 0;
}
static void issued(int ok,const char *msg,void *u){
    valid=ok && msg && strlen(msg)==4 && pleazyng_plex_pin_seconds()>0;
}
static void polled(int state,const char *msg,void *u){
    waiting=state==0 && msg && strstr(msg,"Waiting for approval");
}
int main(void){
    const evo_provider_t *p=&evo_provider_plex;
    if(p->qc_start(issued,NULL) || !valid)return 1;
    int failed=p->qc_poll(polled,NULL) || !waiting;
    p->qc_cancel();
    if(failed || pleazyng_plex_pin_seconds() || p->is_signed_in())return 2;
    puts("Four-character PIN issued, pending on poll, local pairing cancelled");
}
