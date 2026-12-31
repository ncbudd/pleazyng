// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <algorithm>
#include <cerrno>
#include <cstdio>
#include <ctime>
#include <dirent.h>
#include <string>
#include <sys/stat.h>
#include <unistd.h>
#include <vector>

namespace plztv {
// One directory per profile. No playback URL, credentials or media title in
// filenames. Only operate on regular files belonging to the selected title.
struct SubtitleStore {
    using Text=std::string;
    Text root,media;
    static constexpr size_t limit=8u<<20;
    static bool digest(const Text& s){
        return s.size()==64 && s.find_first_not_of("0123456789abcdef")==Text::npos;
    }
    static bool version(const Text& s){
        constexpr char pattern[]="0000-00-00 00-00-00-00-";
        if(s.size()!=sizeof(pattern)-1+64+4 || s.substr(s.size()-4)!=".srt")return false;
        for(size_t i=0;i<sizeof(pattern)-1;i++){
            if(pattern[i]=='0'?(s[i]<'0' || s[i]>'9'):s[i]!=pattern[i])return false;
        }
        return digest(s.substr(sizeof(pattern)-1,64));
    }
    bool directory(bool create=false)const{
        if(root.empty())return false;
        if(create && mkdir(root.c_str(),0700) && errno!=EEXIST)return false;
        struct stat st{};
        return !lstat(root.c_str(),&st) && S_ISDIR(st.st_mode);
    }
    Text path(const Text& name)const{
        if(!digest(media) || !version(name) || !directory())return {};
        auto full=root+"/"+media+"-"+name;
        struct stat st{};
        if(lstat(full.c_str(),&st) || !S_ISREG(st.st_mode))return {};
        return full;
    }
    std::vector<Text> list()const{
        std::vector<Text> names;
        if(!digest(media) || !directory())return names;
        DIR* dir=opendir(root.c_str());
        if(!dir)return names;
        while(auto* entry=readdir(dir)){
            Text name=entry->d_name;
            if(name.rfind(media+"-",0)!=0)continue;
            auto suffix=name.substr(65);
            if(!path(suffix).empty())names.push_back(std::move(suffix));
        }
        closedir(dir);
        std::sort(names.rbegin(),names.rend());
        return names;
    }
    template<class H> Text read(const Text& name)const{
        Text file=path(name),data;
        if(file.empty() || !H::readSettingsBackupFile(file,data,limit) ||
           H::serviceScope(data)!=name.substr(23,64))return {};
        return data;
    }
    template<class H> bool save(const Text& data)const{
        if(data.empty() || data.size()>limit || !digest(media) || !directory(true))return false;
        auto names=list();
        if(names.size()>=20)return false;
        auto hash=H::serviceScope(data);
        if(!digest(hash))return false;
        time_t now=std::time(nullptr);
        std::tm utc{};
        char stamp[32]={};
        if(!gmtime_r(&now,&utc) || !std::strftime(stamp,sizeof stamp,"%Y-%m-%d %H-%M-%S-",&utc))return false;
        // Saves run on the UI thread. Keep distinct saves in the same second.
        int sequence=0;
        for(auto& name:names)if(name.rfind(stamp,0)==0)
            sequence=std::max(sequence,10*(name[20]-'0')+(name[21]-'0')+1);
        if(sequence>99)return false;
        Text name=Text(stamp)+(sequence<10?"0":"")+std::to_string(sequence)+"-"+hash+".srt";
        if(!version(name))return false;
        auto file=root+"/"+media+"-"+name;
        struct stat st{};
        return lstat(file.c_str(),&st) && errno==ENOENT && H::writeSettingsBackupFile(file,data,limit);
    }
    bool remove(const Text& name)const{
        auto file=path(name);
        return !file.empty() && unlink(file.c_str())==0;
    }
    bool purge()const{
        if(root.empty())return false;
        struct stat st{};
        if(lstat(root.c_str(),&st))return errno==ENOENT;
        if(!S_ISDIR(st.st_mode))return false;
        DIR *dir=opendir(root.c_str());
        if(!dir)return false;
        bool ok=true;
        while(auto* entry=readdir(dir)){
            Text name=entry->d_name;
            if(name.size()<=65 || name[64]!='-' || !digest(name.substr(0,64)))continue;
            if(!SubtitleStore{root,name.substr(0,64)}.remove(name.substr(65)))ok=false;
        }
        closedir(dir);
        return rmdir(root.c_str())==0 && ok;
    }
};
}
