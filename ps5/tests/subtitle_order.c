// SPDX-License-Identifier: GPL-3.0-or-later
#include "evo_langpref.h"
#include "pleazyng/subtitle_order.h"
#include <assert.h>
int main(void){
    evo_langpref_set_audio("en");
    evo_langpref_set_subtitle("es");
    assert(evo_langpref_rank("es",'s')==2 && evo_langpref_rank("eng",'s')==1);
    pleazyng_subtitle_order("jpnfraeng");
    assert(!strcmp(evo_langpref_subtitle(),"jpn"));
    assert(evo_langpref_rank("ja",'s')>evo_langpref_rank("fre",'s'));
    assert(evo_langpref_rank("fra",'s')>evo_langpref_rank("en",'s'));
    assert(evo_langpref_rank("en",'s')>=2 && !evo_langpref_rank("es",'s'));
    assert(evo_langpref_rank("en",'a')==2 && !evo_langpref_rank("fr",'a'));
    for(unsigned i=0;i<PLZ_SUB_COUNT;i++){
        pleazyng_subtitle_order(plz_languages[i].code);
        assert(evo_langpref_rank(plz_languages[i].code,'s')==PLZ_SUB_LIMIT+1);
    }
    pleazyng_subtitle_order("deufra");
    pleazyng_subtitle_order("fraengfra");
    pleazyng_subtitle_order("x");
    pleazyng_subtitle_order("xxx");
    assert(!strcmp(evo_langpref_subtitle(),"deu"));
    pleazyng_subtitle_order("");
    assert(!strcmp(evo_langpref_subtitle(),"spa"));
    evo_langpref_set_subtitle("");
    assert(evo_langpref_rank("en",'s')==2);
}
