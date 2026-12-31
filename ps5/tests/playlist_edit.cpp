// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/playlist_edit.hpp"
#include <cassert>
#include <memory>
using E=plz::PlaylistEdit;

static std::string command(const E& edit,E::Action action,const char* body){
    std::unique_ptr<cJSON,decltype(&cJSON_Delete)> data(cJSON_Parse(body),cJSON_Delete);
    assert(data);
    return edit.command(data.get(),action);
}

int main(){
    E e;
    e.list="my-list";e.index=96;e.entry="b";e.expected={"","","b","c"};
    assert(e.query("me")=="/Playlists/my-list/Items?UserId=me&StartIndex=94&Limit=4");
    auto page=R"({"StartIndex":94,"Items":[{"PlaylistItemId":"prev2"},{"PlaylistItemId":"a","Id":"42"},{"PlaylistItemId":"b","Id":"42"},{"PlaylistItemId":"c"}]})";
    assert(command(e,E::Up,page)=="/Playlists/my-list/Items/b/Move/95");
    assert(command(e,E::Down,page)=="/Playlists/my-list/Items/b/Move/97");
    assert(command(e,E::First,page)=="/Playlists/my-list/Items/b/Move/0");
    assert(command(e,E::Remove,page)=="/Playlists/my-list/Items?entryIds=b");
    e.expected[1]="moved";assert(command(e,E::Up,page).empty());
    e.expected[1]="a";e.index=97;assert(command(e,E::Remove,page).empty());
    e.index=96;e.entry="b&other";assert(command(e,E::Remove,page).empty());
    e.plex=true;e.entry="12";e.list="6";e.index=128;e.expected={"","","12","13"};
    auto plex=R"({"MediaContainer":{"offset":126,"Metadata":[{"playlistItemID":10},{"playlistItemID":"11"},{"playlistItemID":12},{"playlistItemID":13}]}})";
    assert(e.query("")=="/playlists/6/items?X-Plex-Container-Start=126&X-Plex-Container-Size=4");
    assert(command(e,E::Up,plex)=="/playlists/6/items/12/move?after=10");
    assert(command(e,E::Down,plex)=="/playlists/6/items/12/move?after=13");
    assert(command(e,E::First,plex)=="/playlists/6/items/12/move?after=0");
    assert(command(e,E::Remove,plex)=="/playlists/6/items/12");
    e.index=1;e.expected={"","11","12",""};
    auto pair=R"({"MediaContainer":{"Metadata":[{"playlistItemID":11},{"playlistItemID":"12"}]}})";
    assert(command(e,E::Up,pair)=="/playlists/6/items/12/move?after=0");
    assert(command(e,E::Down,pair).empty());
    assert(command(e,E::Up,R"({"MediaContainer":{"Metadata":[{"playlistItemID":12},{"playlistItemID":12}]}})").empty());
    assert(command(e,E::Remove,R"({"MediaContainer":{"Metadata":[{},{}]}})").empty());
    assert(command(e,E::Remove,"{}").empty());
}
