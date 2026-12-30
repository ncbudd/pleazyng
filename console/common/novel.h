// SPDX-License-Identifier: GPL-3.0-or-later
// In-memory reader. Never extract an archive to disk or resolve external resources.
// Define PLZ_INFLATE(dst, capacity, src, length) to return a raw DEFLATE byte count.
#pragma once
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <stdio.h>
#include <ctype.h>

#define PLZ_BOOK_CAP (128u<<20)
#define PLZ_PART_CAP (16u<<20)
#define PLZ_PARTS 4096

typedef struct {
    uint32_t start, packed, length, crc;
    unsigned method;
    char name[256];
} PlzLeaf;
typedef struct {
    const uint8_t *data;
    unsigned count;
    int comic, plain;
    PlzLeaf leaf[PLZ_PARTS];
} PlzBook;

static unsigned plz16(const uint8_t *p) {return p[0]+256u*p[1];}
static unsigned plz32(const uint8_t *p) {return plz16(p)+(plz16(p+2)<<16);}
static int plz_extension(const char *name,const char *suffix) {
    size_t n=strlen(name), m=strlen(suffix);
    if(n<m) return 0;
    for(size_t i=0;i<m;i++) if(tolower((unsigned char)name[n-m+i])!=suffix[i])return 0;
    return 1;
}
static int plz_sort_leaf(const void *a,const void *b) {
    const char *p=((const PlzLeaf*)a)->name,*q=((const PlzLeaf*)b)->name;
    while(*p && *q) {
        if(isdigit((unsigned char)*p) && isdigit((unsigned char)*q)) {
            while(*p=='0')++p;
            while(*q=='0')++q;
            int n=0,m=0;
            while(isdigit((unsigned char)p[n]))++n;
            while(isdigit((unsigned char)q[m]))++m;
            if(n!=m)return n-m;
            int d=memcmp(p,q,n);
            if(d)return d;
            p+=n;q+=n;
        } else {
            int d=tolower((unsigned char)*p++)-tolower((unsigned char)*q++);
            if(d)return d;
        }
    }
    return (unsigned char)*p-(unsigned char)*q;
}
static uint8_t *plz_unzip(const PlzBook *b,const PlzLeaf *f) {
    uint8_t *out=(uint8_t*)malloc(f->length+1);
    if(!out)return NULL;
    const uint8_t *p=b->data+f->start;
    if(f->method==0)memcpy(out,p,f->length);
    else if(PLZ_INFLATE((char*)out,(int)f->length,(const char*)p,(int)f->packed)!=(int)f->length) {
        free(out);return NULL;
    }
    out[f->length]=0;
    if(!b->plain) {
        uint32_t crc=~0u, table[256];
        for(unsigned i=0;i<256;++i) {
            unsigned v=i;
            for(int j=0;j<8;++j)v=(v>>1)^((v&1)?0xedb88320u:0);
            table[i]=v;
        }
        for(unsigned i=0;i<f->length;++i)crc=table[(crc^out[i])&255]^(crc>>8);
        if(~crc!=f->crc){free(out);return NULL;}
    }
    return out;
}
static int plz_attr(const char *tag,const char *end,const char *key,char *value,size_t size) {
    size_t n=strlen(key);
    for(const char *p=tag;p<end;p++) {
        if(!isspace((unsigned char)*p) || (size_t)(end-p)<n+3 || memcmp(p+1,key,n))continue;
        const char *q=p+1+n;
        while(q<end && isspace((unsigned char)*q))q++;
        if(q==end||*q++!='=')continue;
        while(q<end && isspace((unsigned char)*q))q++;
        if(q==end||(*q!='\''&&*q!='"'))continue;
        char quote=*q++;
        const char *tail=(const char*)memchr(q,quote,end-q);
        if(!tail || tail==q || (size_t)(tail-q)>=size)return 0;
        memcpy(value,q,tail-q);value[tail-q]=0;return 1;
    }
    return 0;
}
// OPF spine order wins over filenames. Bound the XML pass, ignore external hrefs.
static void plz_spine(PlzBook *b,const PlzLeaf *opf) {
    if(!opf->length || opf->length>(1u<<20))return;
    char *xml=(char*)plz_unzip(b,opf);
    if(!xml)return;
    typedef struct {char id[96]; unsigned index;} Item;
    Item *list=(Item*)calloc(b->count,sizeof(Item));
    PlzLeaf *ordered=(PlzLeaf*)calloc(b->count,sizeof(PlzLeaf));
    if(list && ordered) {
        const char *slash=strrchr(opf->name,'/');
        size_t prefix=slash?(size_t)(slash+1-opf->name):0;
        unsigned n=0,used=0,tags=0;
        for(char *p=xml;(p=strchr(p,'<'))!=NULL && ++tags<32768;) {
            char *end=strchr(p,'>');
            if(!end)break;
            char key[96],name[256];
            if(n<b->count && !strncmp(p,"<item ",6) && plz_attr(p,end,"id",key,sizeof key) &&
               plz_attr(p,end,"href",name,sizeof name)) {
                const char *href=!strncmp(name,"./",2)?name+2:name;
                for(unsigned i=0;i<b->count;i++)
                    if(!strncmp(b->leaf[i].name,opf->name,prefix) && !strcmp(b->leaf[i].name+prefix,href)) {
                        strcpy(list[n].id,key);list[n++].index=i;break;
                    }
            } else if(!strncmp(p,"<itemref",8) && plz_attr(p,end,"idref",key,sizeof key)) {
                for(unsigned i=0;i<n;i++)if(!strcmp(list[i].id,key) && used<b->count) {
                    ordered[used++]=b->leaf[list[i].index];list[i].id[0]=0;break;
                }
            }
            p=end+1;
        }
        if(used){memcpy(b->leaf,ordered,used*sizeof(*ordered));b->count=used;}
    }
    free(xml);free(list);free(ordered);
}
static int plz_book_open(PlzBook *b,const char *name,const uint8_t *data,size_t n) {
    if(!b||!data||!n||n>PLZ_BOOK_CAP)return 0;
    b->data=data;b->count=0;b->plain=plz_extension(name,".txt");b->comic=plz_extension(name,".cbz");
    if(b->plain) {
        if(n>PLZ_PART_CAP || memchr(data,0,n))return 0;
        memset(b->leaf,0,sizeof(PlzLeaf));b->leaf->length=(unsigned)n;b->count=1;return 1;
    }
    if(n<22 || (!b->comic && !plz_extension(name,".epub")))return 0;
    size_t e=n-22;
    while(plz32(data+e)!=0x06054b50 || e+22+plz16(data+e+20)!=n) {
        if(!e || n-e>=65557)return 0;
        --e;
    }
    const uint8_t *tail=data+e;
    unsigned count=plz16(tail+10);
    size_t start=plz32(tail+16), pos=start;
    if(plz32(tail+4)||count!=plz16(tail+8)||count>16384||start>e||plz32(tail+12)!=e-start)return 0;
    PlzLeaf opf;
    memset(&opf,0,sizeof opf);
    for(unsigned i=0;i<count;++i) {
        if(e-pos<46)return 0;
        const uint8_t *p=data+pos;
        if(plz32(p)!=0x02014b50)return 0;
        unsigned len=plz16(p+28);
        pos+=46+len+plz16(p+30)+plz16(p+32);
        if(pos>e)return 0;
        if(!len||len>255||memchr(p+46,0,len))continue;
        PlzLeaf f;
        memset(&f,0,sizeof f);memcpy(f.name,p+46,len);
        int package=!b->comic && plz_extension(f.name,".opf");
        if(!package && !(b->comic ?
            (plz_extension(f.name,".jpg") || plz_extension(f.name,".jpeg") || plz_extension(f.name,".png")) :
            (plz_extension(f.name,".xhtml") || plz_extension(f.name,".htm") || plz_extension(f.name,".html"))))continue;
        if(!strncmp(f.name,"__MACOSX/",9))continue;
        size_t local=plz32(p+42);
        f.method=plz16(p+10);f.packed=plz32(p+20);f.length=plz32(p+24);f.crc=plz32(p+16);
        if(!f.length)continue;
        if((plz16(p+8)&1) || (f.method!=8 && f.method!=0) || (!f.method && f.length!=f.packed) ||
           f.length>PLZ_PART_CAP || local>start || start-local<30 || plz32(data+local)!=0x04034b50)return 0;
        local+=30+plz16(data+local+26)+plz16(data+local+28);
        if(local>start || f.packed>start-local)return 0;
        f.start=(unsigned)local;
        if(package){opf=f;continue;}
        if(b->count>=PLZ_PARTS)return 0;
        b->leaf[b->count++]=f;
    }
    qsort(b->leaf,b->count,sizeof(PlzLeaf),plz_sort_leaf);
    if(!b->comic)plz_spine(b,&opf);
    return b->count>0;
}
static void plz_readable(char *s) {
    char *out=s;
    int suppress=0;
    while(*s) {
        if(*s=='<') {
            char *end=strchr(s,'>');
            if(!end)break;
            if(!strncmp(s,"<head>",6)||!strncmp(s,"<style",6)||!strncmp(s,"<script",7))suppress++;
            if(!strncmp(s,"</head>",7)||!strncmp(s,"</style>",8)||!strncmp(s,"</script>",9)) {
                if(suppress)suppress--;
            }
            if(!suppress && (!strncmp(s,"</p",3)||!strncmp(s,"<br",3)||(!strncmp(s,"</h",3)&&isdigit((unsigned char)s[3]))||
                            !strncmp(s,"</div",5))) *out++='\n';
            s=end+1;
        } else if(suppress)++s;
        else if(!strncmp(s,"&amp;",5)){*out++='&';s+=5;}
        else if(!strncmp(s,"&lt;",4)){*out++='<';s+=4;}
        else if(!strncmp(s,"&gt;",4)){*out++='>';s+=4;}
        else if(!strncmp(s,"&nbsp;",6)){*out++=' ';s+=6;}
        else if(!strncmp(s,"&quot;",6)){*out++='"';s+=6;}
        else if(*s!='\n' && *s!='\t' && *s!='\r')*out++=*s++;
        else {*out++=' ';++s;}
    }
    *out=0;
}
// UTF-8 line breaks. Retain byte offsets for exact resume across font changes.
static size_t plz_line(const char *s,unsigned cols) {
    size_t i=0,last=0;
    while(s[i] && cols--) {
        if(s[i]=='\n')return i+1;
        if(s[i]==' ')last=i+1;
        ++i;
        while((s[i]&0xc0)==0x80)++i;
    }
    return s[i] && last ? last:i;
}
static uint64_t plz_book_id(const uint8_t *data,size_t n) {
    uint64_t v=14695981039346656037ULL;
    for(size_t i=0;i<n;i++) v=(v^data[i])*1099511628211ULL;
    return v;
}
