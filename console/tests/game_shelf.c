// SPDX-License-Identifier: GPL-3.0-or-later
#include "game_shelf.h"
#include <assert.h>
int main(int argc,char **argv) {
    static PlzShelf s,again;
    PlzGame a,b;
    assert(argc==2 && plz_shelf_load(&s,argv[1]) && !s.count);
    uint64_t id;
    assert(plz_game_number("18446744073709551615",&id) && id==UINT64_MAX);
    assert(!plz_game_number("18446744073709551616",&id) && !plz_game_number("-1",&id));
    assert(!plz_game_make(&a,"http://user@pc",1,4,"test"));
    assert(!plz_game_make(&a,"pc",1,0,"No app"));
    assert(!plz_game_make(&a,"pc",1,1,"Title\ninjection"));
    assert(!plz_game_make(&a,"pc",1,1,"\xe2\x82"));
    assert(plz_game_make(&a,"office:47989",1,9,"Étoile") && plz_game_put(&s,a));
    a.favorite=1;a.opened=2;
    assert(plz_game_put(&s,a) && s.count==1);
    assert(plz_game_make(&b,"office:47989",0,9,"Puzzle") && plz_game_put(&s,b));
    b.opened=3;assert(plz_game_put(&s,b));
    assert(plz_game_make(&b,"10.0.0.3",0,9,"Puzzle") && plz_game_put(&s,b));
    assert(plz_shelf_save(&s,argv[1]) && plz_shelf_load(&again,argv[1]) && again.count==3);
    int list[PLZ_GAMES];
    assert(plz_game_list(&again,list,0,"puzzle")==2);
    assert(plz_game_list(&again,list,0,"OFFICE")==2);
    assert(plz_game_list(&again,list,1,"")==1 && list[0]==0);
    assert(plz_game_list(&again,list,2,"")==2 && list[0]==1);
    plz_game_remove(&again,0);
    assert(plz_game_find(&again,&a)<0 && plz_game_find(&again,&b)==1);
    for(int i=2;i<PLZ_GAMES;i++) {
        b.app=100+i;b.opened=i+100;assert(plz_game_put(&again,b));
    }
    assert(plz_game_list(&again,list,2,"")==30 && list[0]==PLZ_GAMES-1);
    assert(!plz_game_put(&again,a) && plz_shelf_save(&again,argv[1]));
    assert(plz_shelf_load(&s,argv[1])&&s.count==PLZ_GAMES);
    FILE *bad=fopen(argv[1],"ab");assert(bad);fputs("truncated",bad);fclose(bad);
    assert(!plz_shelf_load(&s,argv[1])&&!s.count);
    puts("Game library roundtrip, identity, favorites, recents, search and corrupt data checks passed");
}
