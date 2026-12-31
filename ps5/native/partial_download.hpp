// SPDX-License-Identifier: GPL-3.0-or-later
// Private media checkpoints. The transfer still resolves a fresh source and
// proves permission and representation identity before appending any bytes.
    static constexpr size_t downloadBlock=2u<<20;
    inline static std::set<string> activePartials;
    string partialPath(const OfflineCopy& copy)const{
        return downloadsRoot()+"/.partial-"+serviceScope(copy.identity+"\n"+copy.provider+"\n"+copy.id);
    }
    struct Partial {
        OfflineCopy copy;
        string title,version;
        size_t saved=0;
    };
    Partial readPartial(const string& path)const{
        string bytes;
        if(!readSettingsBackupFile(path+".json",bytes,4096))return {};
        Json j(cJSON_ParseWithLength(bytes.data(),bytes.size()),cJSON_Delete);
        auto o=j.get();
        Partial p;
        p.copy.provider=str(o,"provider");p.copy.id=str(o,"item");p.copy.identity=str(o,"owner");
        p.title=str(o,"title");p.version=str(o,"version");
        auto size=prop(o,"size"),pos=prop(o,"saved");
        if(!offlineId(p.copy.provider,p.copy.id) || path!=partialPath(p.copy) ||
           p.copy.identity.size()!=64 || p.version.size()!=64 || !Party::validText(p.title,512) ||
           p.title.empty() || !cJSON_IsNumber(size) || !cJSON_IsNumber(pos) ||
           !(size->valuedouble>downloadBlock && size->valuedouble<=double(1ull<<43) &&
             pos->valuedouble>0 && pos->valuedouble<size->valuedouble))return {};
        p.copy.size=size_t(size->valuedouble);
        p.saved=size_t(pos->valuedouble);
        if(p.saved%downloadBlock || p.saved!=pos->valuedouble || p.copy.size!=size->valuedouble)return {};
        return p;
    }
    bool checkpoint(Transfer& f){
        if(f.version.empty() || f.pos==f.size)return true;
        if(std::fflush(f.fd) || fsync(fileno(f.fd)))return false;
        Json j(cJSON_CreateObject(),cJSON_Delete);
        auto o=j.get();
        cJSON_AddStringToObject(o,"provider",f.copy.provider.c_str());
        cJSON_AddStringToObject(o,"item",f.copy.id.c_str());
        cJSON_AddStringToObject(o,"owner",f.copy.identity.c_str());
        cJSON_AddStringToObject(o,"version",f.version.c_str());
        cJSON_AddStringToObject(o,"title",f.title.c_str());
        cJSON_AddNumberToObject(o,"size",f.size);
        cJSON_AddNumberToObject(o,"saved",f.pos);
        if(!writeSettingsBackupFile(f.partial+".json",asJson(o),4096))return false;
        f.keep=true;
        return true;
    }
    // Returns -1 on a refused append, 0 to write this block, 1 to continue
    // from the durable cursor. The first range is checked again on restart.
    int validateBlock(Transfer& f,const string& packet,size_t& prefix){
        if(f.partial.empty())return 0;
        if(packet.empty() || f.copy.identity!=offlineIdentity(f.copy.provider,f.copy.id))return -1;
        size_t n=static_cast<unsigned char>(packet[0]);
        prefix=n+1;
        if(n>127 || packet.size()<prefix)return -1;
        string version;
        if(n){
            string resource=f.url.substr(0,f.url.find_first_of("?#"));
            version=serviceScope(resource+"\n"+std::to_string(f.size)+"\n"+packet.substr(1,n));
        }
        if(f.pos)return version==f.version?0:-1;
        struct stat st{};
        bool existing=!lstat((f.partial+".json").c_str(),&st);
        if(!existing && errno!=ENOENT)return -1;
        if(!existing && version.empty())return 0;
        if(version.empty() || packet.size()!=prefix+downloadBlock)return -1;
        auto previous=existing?readPartial(f.partial):Partial{};
        if(existing && (previous.version!=version || previous.copy.identity!=f.copy.identity ||
                        previous.copy.id!=f.copy.id || previous.copy.provider!=f.copy.provider ||
                        previous.copy.size!=f.size))return -1;
        string path=f.partial+".part";
        int fd=open(path.c_str(),O_RDWR|O_NOFOLLOW|(existing?0:O_CREAT|O_EXCL),0600);
        if(fd<0)return -1;
        bool valid=!fstat(fd,&st) && S_ISREG(st.st_mode) && st.st_nlink==1;
        if(existing && valid){
            // A crash can leave an uncommitted tail. Compare the first
            // block too, then discard only the uncommitted staging bytes.
            valid=st.st_size>=off_t(previous.saved) && st.st_size<=off_t(f.size);
            char sample[8192];
            for(size_t pos=0;valid && pos<downloadBlock;pos+=sizeof sample)
                valid=read(fd,sample,sizeof sample)==ssize_t(sizeof sample) &&
                      !std::memcmp(sample,packet.data()+prefix+pos,sizeof sample);
            if(valid)valid=!ftruncate(fd,off_t(previous.saved)) && lseek(fd,0,SEEK_END)==off_t(previous.saved);
        }
        FILE* output=valid?fdopen(fd,"r+b"):nullptr;
        if(!output){close(fd);if(!existing)unlink(path.c_str());return -1;}
        std::fclose(f.fd);std::remove(f.temp.c_str());
        f.fd=output;f.temp=path;f.pos=previous.saved;f.keep=existing;f.version=version;
        return existing?1:0;
    }
    void unfinishedDownloads(){
        show("Unfinished downloads","Resume the original file or discard the partial copy.");
        auto dir=opendir(downloadsRoot().c_str());
        if(!dir)return;
        // An interruption between a staging write and its metadata rename
        // may leave only one file. Keep those entries visible for discard.
        std::set<string> paths;
        while(auto entry=readdir(dir)){
            string name=entry->d_name;
            if(name.size()!=78 || name.rfind(".partial-",0)!=0 ||
               (name.substr(73)!=".json" && name.substr(73)!=".part") ||
               name.substr(9,64).find_first_not_of("0123456789abcdef")!=string::npos)continue;
            paths.insert(downloadsRoot()+"/"+name.substr(0,73));
        }
        closedir(dir);
        for(const string& path:paths){
            if(activePartials.count(path))continue;
            auto partial=readPartial(path);
            struct stat st{};
            bool valid=partial.saved>0 && !lstat((path+".part").c_str(),&st) && S_ISREG(st.st_mode) &&
                st.st_nlink==1 && st.st_size>=off_t(partial.saved) && st.st_size<=off_t(partial.copy.size);
            string label=valid?partial.title:"Incomplete transfer";
            string detail=valid?std::to_string(partial.saved*100/partial.copy.size)+"% saved":"Cannot read checkpoint";
            add(label,detail,partial.copy.provider,[this,path,label,partial,valid]{
                show(label,"Only the downloaded portion is stored here.");
                auto c=partial.copy;
                if(valid)add("Resume download","Check account, access and file version","",[this,c,partial]{
                    if(c.identity!=offlineIdentity(c.provider,c.id)){
                        page.hint="Reconnect the original server account.";return;
                    }
                    auto item=std::make_shared<TitleItem>();
                    item->provider=c.provider;item->id=c.id;item->title=partial.title;
                    item->resume=-1;
                    back();back();downloadTitle(item);
                });
                add("Discard partial copy","Keep completed downloads","",[this,path]{
                    confirmed("Discard partial copy","Delete only these unfinished download files?",[this,path]{
                        if(activePartials.count(path)){page.hint="Transfer in progress.";return;}
                        if((unlink((path+".part").c_str()) && errno!=ENOENT) ||
                           (unlink((path+".json").c_str()) && errno!=ENOENT)){
                            page.hint="Could not discard the partial copy.";return;
                        }
                        back();back();unfinishedDownloads();
                    });
                });
            });
        }
        if(page.rows.empty())page.hint="No paused transfers";
    }
