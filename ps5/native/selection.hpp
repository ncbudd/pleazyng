// SPDX-License-Identifier: GPL-3.0-or-later
// Included inside Hub. A selection is a snapshot of the visible filtered
// catalog. Never infer item identity from display names or list positions.
    struct Selection {
        vector<TitlePtr> titles;
        std::set<size_t> selected;
        vector<size_t> queue;
        size_t cursor=0;
        unsigned version=0;
        string owner;
        bool target=false,pending=false;
    };
    using SelectionPtr=std::shared_ptr<Selection>;
    SelectionPtr runningSelection;
    static SelectionPtr selectVisible(const vector<Row>& rows){
        auto s=std::make_shared<Selection>();
        std::set<std::pair<string,string>> seen;
        for(const auto& r:rows){
            auto v=r.item;
            if(!v || v->id.empty() || v->folder || v->live || !v->video)continue;
            auto *src=evo_provider_find(v->provider.c_str());
            if(!src || !src->item_action || !src->id || src->id!=v->provider)continue;
            if(seen.emplace(v->provider,v->id).second)s->titles.push_back(v);
        }
        return s;
    }
    void selectionMenu(SelectionPtr s,bool remember,int pos=0){
        const string count=std::to_string(s->selected.size());
        const bool all=s->selected.size()==s->titles.size();
        show("Select titles",count+" selected. Only videos in the filtered page are listed.",remember);
        add(all?"Clear selection":"Select all","This page only",std::to_string(s->titles.size()),[this,s,all]{
            s->selected.clear();
            if(!all)for(size_t i=0;i<s->titles.size();++i)s->selected.insert(i);
            selectionMenu(s,false);
        });
        for(bool target:{true,false}){
            add(target?"Mark watched":"Mark unwatched","Review before updating servers",count,[this,s,target]{
                if(s->selected.empty()){page.hint="Select at least one video.";return;}
                size_t progress=0;
                for(auto i:s->selected)if(s->titles[i]->resume>0)++progress;
                show(target?"Mark watched":"Mark unwatched","This resets playback progress on the selected copies.");
                add("Cancel","Leave watch history unchanged","",[this]{back();});
                add("Apply to selected",std::to_string(progress)+" with saved progress. Circle stops remaining writes.",
                    std::to_string(s->selected.size()),[this,s,target]{
                        activeProfileAction([this,s,target]{
                            s->queue.assign(s->selected.begin(),s->selected.end());
                            s->version=generation;s->target=target;s->cursor=0;
                            s->pending=false;s->owner=profileStore.activeId();
                            runningSelection=s;busy=true;pumpSelection();
                        });
                    });
            });
        }
        const size_t start=pos<3?0:(size_t(pos-3)/500)*500;
        for(size_t i=start;i<std::min(start+500,s->titles.size());++i){
            const auto v=s->titles[i];
            string info=v->name+"   "+(v->resume>0?"Resume "+playbackClock(v->resume):
                v->played?string("Watched"):string("Unwatched"));
            add(v->title,info,s->selected.count(i)?"Selected":"",[this,s,i]{
                if(!s->selected.erase(i))s->selected.insert(i);
                selectionMenu(s,false,int(i+3));
            },{},v);
        }
        if(start)add("Previous videos","Keep the selection","",[this,s,start]{selectionMenu(s,false,int(start-500+3));});
        if(start+500<s->titles.size())add("More videos","Keep the selection","",[this,s,start]{selectionMenu(s,false,int(start+500+3));});
        page.pos=std::clamp(pos-int(start),0,int(page.rows.size())-1);
    }
    // Advance at most one provider write per frame, including synchronous
    // providers. A canceled or replaced session may not dispatch another item.
    bool selectionCurrent(const SelectionPtr& s)const{
        return s && runningSelection==s && visible && busy && generation==s->version &&
            profileStore.activeId()==s->owner;
    }
    void pumpSelection(){
        auto s=runningSelection;
        if(!s)return;
        if(!selectionCurrent(s)){runningSelection.reset();return;}
        if(s->pending)return;
        if(s->cursor==s->queue.size()){
            runningSelection.reset();busy=false;loading="Connecting";back();
            if(s->selected.empty()){
                back();page.hint="Updated "+std::to_string(s->queue.size())+" videos.";
            }else{
                selectionMenu(s,false,s->target?1:2);
                page.hint=std::to_string(s->selected.size())+" failed. Only these videos remain selected for retry.";
            }
            return;
        }
        const auto i=s->queue[s->cursor++];
        const auto& v=s->titles[i];
        loading="Updating "+std::to_string(s->cursor)+" of "+std::to_string(s->queue.size())+"   ·   "+v->name;
        auto src=evo_provider_find(v->provider.c_str());
        if(!src || !src->id || src->id!=v->provider || !src->item_action)return;
        struct Write {Hub* h;SelectionPtr selection;size_t index;};
        auto req=new Write{this,s,i};s->pending=true;
        int rc=src->item_action(v->id.c_str(),s->target?"played":"unplayed",[](int ok,const char*,void* arg){
            std::unique_ptr<Write> job(static_cast<Write*>(arg));
            auto& h=*job->h;auto state=job->selection;
            if(!h.selectionCurrent(state))return;
            state->pending=false;
            if(!ok)return;
            state->selected.erase(job->index);
            h.syncTitleFlag(state->titles[job->index],true,state->target);
        },req);
        if(rc){delete req;s->pending=false;}
    }
