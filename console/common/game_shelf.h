// SPDX-License-Identifier: GPL-3.0-or-later
// A saved game is a launch hint. Always reconnect via the normal pairing UI.
// No pairing key, PIN, session, token or URL belongs in this file.
#pragma once
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <errno.h>
#define PLZ_GAMES 256
#define PLZ_GAME_LINE 512
typedef struct {
    char host[136],title[256];
    uint64_t app,opened;
    int moon,favorite;
} PlzGame;
typedef struct { PlzGame rows[PLZ_GAMES];int count; } PlzShelf;

static inline int plz_game_number(const char *p,uint64_t *out) {
    if(!p||!*p||!out)return 0;
    uint64_t n=0;
    for(;*p;p++) {
        unsigned digit=(unsigned)(*p-'0');
        if(digit>9||n>(UINT64_MAX-digit)/10)return 0;
        n=n*10+digit;
    }
    *out=n;return 1;
}
static inline int plz_game_valid(const PlzGame *g) {
    if(!g->host[0]||!g->title[0]||(g->moon&&!g->app)||g->opened>INT64_MAX||
       (unsigned)g->moon>1||(unsigned)g->favorite>1)return 0;
    if(strspn(g->host,"0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ.-:")!=strlen(g->host))return 0;
    const unsigned char *p=(const unsigned char*)g->title;
    int visible=0;
    while(*p) {
        unsigned c=*p++;
        if(c<32 || c==127)return 0;
        if(c!=32)visible=1;
        if(c<128)continue;
        if(c<194||c>244)return 0;
        if((c==224&&*p<160)||(c==237&&*p>=160)||(c==240&&*p<144)||(c==244&&*p>=144))return 0;
        for(int k=c<224?1:c<240?2:3;k;k--)if((*p++&192)!=128)return 0;
    }
    return visible;
}
static inline int plz_game_make(PlzGame *g,const char *host,int moon,uint64_t id,const char *title) {
    if(!host||!title||strlen(host)>=sizeof g->host||strlen(title)>=sizeof g->title)return 0;
    memset(g,0,sizeof *g);
    strcpy(g->host,host);strcpy(g->title,title);g->app=id;g->moon=moon;
    return plz_game_valid(g);
}
static inline int plz_game_find(const PlzShelf *s,const PlzGame *g) {
    for(int i=0;i<s->count;i++) {
        const PlzGame *r=s->rows+i;
        if(g->moon==r->moon&&g->app==r->app&&!strcmp(g->host,r->host))return i;
    }
    return -1;
}
static inline int plz_game_put(PlzShelf *s,PlzGame g) {
    if(!plz_game_valid(&g))return 0;
    int i=plz_game_find(s,&g);
    if(i<0) {
        if(s->count>=PLZ_GAMES)return 0;
        i=s->count++;
    }
    s->rows[i]=g;return 1;
}
static inline void plz_game_remove(PlzShelf *s,int i) {
    if(i<0||i>=s->count)return;
    s->count--;
    memmove(s->rows+i,s->rows+i+1,(s->count-i)*sizeof(PlzGame));
}
static inline unsigned plz_game_lower(unsigned c){return c>='A'&&c<='Z'?c+32:c;}
static inline int plz_game_matches(const char *title,const char *query){
    if(!*query)return 1;
    for(;*title;title++){
        int i=0;
        while(query[i] && title[i] && plz_game_lower((unsigned char)title[i])==plz_game_lower((unsigned char)query[i]))i++;
        if(!query[i])return 1;
    }
    return 0;
}
// 0 all, 1 favorites, 2 recently opened. Keep selection independent of storage order.
static inline int plz_game_list(const PlzShelf *s,int *indices,int filter,const char *query) {
    int count=0;
    for(int i=0;i<s->count;i++){
        const PlzGame *g=s->rows+i;
        if((filter==1&&!g->favorite)||(filter==2&&!g->opened)||
           (!plz_game_matches(g->title,query)&&!plz_game_matches(g->host,query)))continue;
        int j=count++;
        for(;j>0;j--){
            const PlzGame *before=s->rows+indices[j-1];
            if(filter==2?g->opened<=before->opened:strcmp(g->title,before->title)>=0)break;
            indices[j]=indices[j-1];
        }
        indices[j]=i;
    }
    return filter==2&&count>30?30:count;
}
static inline int plz_game_format(char *line,const PlzGame *g) {
    if(!plz_game_valid(g))return 0;
    int n=snprintf(line,PLZ_GAME_LINE,"%d\t%s\t%llu\t%d\t%llu\t%s",g->moon,g->host,
        (unsigned long long)g->app,g->favorite,(unsigned long long)g->opened,g->title);
    return n>0 && n<PLZ_GAME_LINE;
}
static inline int plz_game_parse(PlzGame *g,char *line) {
    char *field[6];field[0]=line;
    for(int i=1;i<6;i++) {
        char *p=strchr(field[i-1],'\t');if(!p)return 0;
        *p=0;field[i]=p+1;
    }
    uint64_t app,moon,star,opened;
    if(!plz_game_number(field[0],&moon)||moon>1||!plz_game_number(field[2],&app)||
       !plz_game_number(field[3],&star)||star>1||!plz_game_number(field[4],&opened)||opened>INT64_MAX||
       !plz_game_make(g,field[1],(int)moon,app,field[5]))return 0;
    g->favorite=(int)star;g->opened=opened;return 1;
}
#ifndef _WIN32
static inline int plz_shelf_load(PlzShelf *s,const char *file) {
    s->count=0;
    FILE *f=fopen(file,"rb");
    if(!f)return errno==ENOENT;
    char line[PLZ_GAME_LINE];
    int good=fgets(line,sizeof line,f)&&!strcmp(line,"Pleazyng Games 1\n");
    while(good&&fgets(line,sizeof line,f)){
        size_t n=strlen(line);PlzGame g;
        if(!n||line[n-1]!='\n'){good=0;break;}
        line[n-1]=0;
        good=plz_game_parse(&g,line)&&plz_game_find(s,&g)<0&&plz_game_put(s,g);
    }
    if(ferror(f)||!feof(f))good=0;
    fclose(f);
    if(!good)s->count=0;
    return good;
}
static inline int plz_shelf_save(const PlzShelf *s,const char *file) {
    char path[1024],line[PLZ_GAME_LINE];
    int n=snprintf(path,sizeof path,"%s.tmp",file);
    if(n<=0||(size_t)n>=sizeof path)return 0;
    FILE *f=fopen(path,"wb");
    if(!f)return 0;
    int good=fputs("Pleazyng Games 1\n",f)>=0;
    for(int i=0;i<s->count&&good;i++)
        good=plz_game_format(line,s->rows+i)&&fprintf(f,"%s\n",line)>0;
    if(fclose(f))good=0;
    if(good&&rename(path,file)==0)return 1;
    remove(path);return 0;
}
#endif
