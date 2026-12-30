// SPDX-License-Identifier: GPL-3.0-or-later
// Existing Pleazyng gateway protocol. Never place either key in a URL.
#pragma once
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <ctype.h>

static int plz_key(const char *s) {
    return s && strlen(s)==64 && strspn(s,"0123456789abcdefABCDEF")==64;
}
static int plz_gateway(const char *s) {
    if(!s||strncmp(s,"https://",8))return 0;
    s+=8;
    size_t host=strspn(s,"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789.-");
    if(!host||host>253||s[0]=='.'||s[host-1]=='.')return 0;
    s+=host;
    if(!*s)return 1;
    if(*s++!=':' || !*s || strlen(s)>5)return 0;
    unsigned port=0;
    while(*s) {
        if(!isdigit((unsigned char)*s))return 0;
        port=port*10+(*s++-'0');
    }
    return port>0&&port<=65535;
}
static uint64_t plz_sequence(const char *p,size_t length) {
    uint64_t value=0;
    while(length && (*p==' '||*p=='\t')){++p;--length;}
    while(length && isdigit((unsigned char)*p)) {
        unsigned digit=*p++-'0';
        if(value>(UINT64_MAX-digit)/10)return 0;
        value=value*10+digit;--length;
    }
    while(length && isspace((unsigned char)*p)){++p;--length;}
    return length?0:value;
}
static int plz_media(const uint8_t *data,size_t size,uint64_t seq,uint64_t last,int sound) {
    if(!data||size<2||seq<=last)return 0;
    if(sound)return size==19244 && !memcmp(data,"RIFF",4) && !memcmp(data+8,"WAVEfmt ",8) &&
        !memcmp(data+20,"\1\0\2\0\200\273\0\0",8) && data[34]==16 && !data[35] &&
        !memcmp(data+36,"data\0\113\0\0",8);
    return size<=(512u<<10)&&data[0]==255&&data[1]==216;
}
static int plz_axis(int v) {return v<-32767?-32767:v>32767?32767:v>-2200&&v<2200?0:v;}
static void plz_pad(char out[160],unsigned mask,int analog,int x,int y,int u,int v,int l,int r) {
    if(!analog)snprintf(out,160,"{\"mask\":%u}",mask);
    else snprintf(out,160,"{\"mask\":%u,\"axes\":[%d,%d,%d,%d,%d,%d]}",mask,
        plz_axis(x),plz_axis(y),plz_axis(u),plz_axis(v),plz_axis(l),plz_axis(r));
}
