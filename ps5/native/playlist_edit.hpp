// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "cJSON.h"
#include <algorithm>
#include <array>
#include <cmath>
#include <string>

namespace plz {
// The server identifies each occurrence separately. Read just the affected
// neighborhood immediately before editing so duplicate tracks remain distinct.
struct PlaylistEdit {
    using Text=std::string;
    enum Action { Remove, Up, Down, First };
    bool plex=false;
    int index=0;
    Text list,entry;
    // Indexed relative to the original position: -2, -1, 0, +1. An empty
    // slot outside the loaded page can be supplied by the fresh server read.
    std::array<Text,4> expected{};
    int pageSize()const{return plex?128:96;}
    int start()const{return std::max(0,index-2);}
    int destination(Action action)const{
        return action==First?0:action==Up?index-1:action==Down?index+1:index;
    }
    Text query(const Text& user)const{
        auto offset=std::to_string(start());
        return plex?"/playlists/"+list+"/items?X-Plex-Container-Start="+offset+"&X-Plex-Container-Size=4":
            "/Playlists/"+list+"/Items?UserId="+user+"&StartIndex="+offset+"&Limit=4";
    }
    static bool valid(const Text& id,bool numeric){
        return !id.empty() && id.size()<=128 && id!="." && id!=".." &&
            id.find_first_not_of(numeric?"0123456789":"0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz_.-")==Text::npos;
    }
    Text occurrence(cJSON* item)const{
        auto id=cJSON_GetObjectItemCaseSensitive(item,plex?"playlistItemID":"PlaylistItemId");
        Text s;
        if(cJSON_IsString(id) && id->valuestring)s=id->valuestring;
        else if(plex && cJSON_IsNumber(id) && id->valuedouble>=1 && id->valuedouble<=9007199254740991. &&
                std::floor(id->valuedouble)==id->valuedouble)s=std::to_string(static_cast<long long>(id->valuedouble));
        return valid(s,plex)?s:Text{};
    }
    Text command(cJSON* response,Action action)const{
        if(index<0 || index>128128 || !valid(list,plex) || !valid(entry,plex))return {};
        auto data=plex?cJSON_GetObjectItemCaseSensitive(response,"MediaContainer"):response;
        auto offset=cJSON_GetObjectItemCaseSensitive(data,plex?"offset":"StartIndex");
        if(offset && (!cJSON_IsNumber(offset) || offset->valuedouble!=start()))return {};
        auto rows=cJSON_GetObjectItemCaseSensitive(data,plex?"Metadata":"Items");
        if(!cJSON_IsArray(rows) || cJSON_GetArraySize(rows)>4)return {};
        std::array<Text,4> actual;
        int n=0;
        for(auto item=rows->child;item;item=item->next,++n){
            int slot=start()+n-index+2;
            if(slot>3)break;
            actual[slot]=occurrence(item);
            if(actual[slot].empty() ||
               std::find(actual.begin(),actual.begin()+slot,actual[slot])!=actual.begin()+slot)return {};
        }
        if(actual[2]!=entry)return {};
        for(int k=0;k<4;k++)if(!expected[k].empty() && expected[k]!=actual[k])return {};
        if(action==Remove)return plex?"/playlists/"+list+"/items/"+entry:
            "/Playlists/"+list+"/Items?entryIds="+entry;
        if((action==Down && actual[3].empty()) || (action!=Down && (index==0 || actual[1].empty())))return {};
        if(!plex)return "/Playlists/"+list+"/Items/"+entry+"/Move/"+std::to_string(destination(action));
        Text after=action==Down?actual[3]:action==First || index==1?"0":actual[0];
        if(after.empty())return {};
        return "/playlists/"+list+"/items/"+entry+"/move?after="+after;
    }
};
}
