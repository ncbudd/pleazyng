// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stdint.h>
#include <string.h>

// Store ISO 639-2/T codes in the profile so display order can change.
// The player reads a single packed list without locking the demux thread.
enum { PLZ_SUB_LIMIT=12 };
typedef struct {const char* code;const char* label;} PlzSubtitleLanguage;
static const PlzSubtitleLanguage plz_languages[]={
    {"ara","Arabic"},{"bul","Bulgarian"},{"zho","Chinese"},{"hrv","Croatian"},
    {"ces","Czech"},{"dan","Danish"},{"nld","Dutch"},{"eng","English"},
    {"fin","Finnish"},{"fra","French"},{"deu","German"},{"ell","Greek"},
    {"heb","Hebrew"},{"hin","Hindi"},{"hun","Hungarian"},{"ind","Indonesian"},
    {"ita","Italian"},{"jpn","Japanese"},{"kor","Korean"},{"nor","Norwegian"},
    {"pol","Polish"},{"por","Portuguese"},{"ron","Romanian"},{"rus","Russian"},
    {"spa","Spanish"},{"swe","Swedish"},{"tha","Thai"},{"tur","Turkish"},
    {"ukr","Ukrainian"},{"vie","Vietnamese"}
};
enum { PLZ_SUB_COUNT=sizeof(plz_languages)/sizeof(plz_languages[0]) };
static inline int plz_pack_languages(const char *codes,uint64_t *result){
    if(!codes || !result || strlen(codes)>3*PLZ_SUB_LIMIT || strlen(codes)%3)return 0;
    uint64_t value=0;
    unsigned seen=0;
    for(unsigned n=0;*codes;codes+=3,n+=5){
        unsigned i=0;
        while(i<PLZ_SUB_COUNT && memcmp(plz_languages[i].code,codes,3))++i;
        if(i==PLZ_SUB_COUNT || (seen&(1u<<i)))return 0;
        seen|=1u<<i;
        value|=(uint64_t)(i+1)<<n;
    }
    *result=value;return 1;
}
#ifdef __cplusplus
extern "C" {
#endif
void pleazyng_subtitle_order(const char *codes);
#ifdef __cplusplus
}
#endif

#ifdef PLZ_SUB_ORDER_IMPLEMENTATION
_Static_assert(PLZ_SUB_COUNT<32 && PLZ_SUB_LIMIT*5<=64,"subtitle language capacity");
static uint64_t plz_sub_order;
void pleazyng_subtitle_order(const char *codes){
    uint64_t value;
    if(plz_pack_languages(codes,&value))__atomic_store_n(&plz_sub_order,value,__ATOMIC_RELEASE);
}
static const char *plz_first_subtitle(const char *fallback){
    unsigned i=(unsigned)(__atomic_load_n(&plz_sub_order,__ATOMIC_ACQUIRE)&31);
    return i?plz_languages[i-1].code:fallback;
}
static int plz_rank_language(const char *code){
    uint64_t order=__atomic_load_n(&plz_sub_order,__ATOMIC_ACQUIRE);
    if(!order)return -1;
    for(int score=PLZ_SUB_LIMIT+1;order;order>>=5,--score)
        if(!strcmp(code,plz_languages[(order&31)-1].code))return score;
    return 0;
}
#endif
