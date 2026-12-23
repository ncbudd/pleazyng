// SPDX-License-Identifier: GPL-3.0-or-later
// The history stack retains the cursor and provider rows, never a full page of
// bitmaps. A late thumbnail response can only fill its original visible card.
    bool catalogList=false;
    plztv::Gallery gallery;
    unsigned galleryGeneration=0;
    std::shared_ptr<int> pendingPosters=std::make_shared<int>(0);

    bool hasGallery()const{
        return visible && page.gallery && !catalogList && !busy && !page.rows.empty() &&
               !reading && !mosaic.active && !game.live();
    }
    void syncGallery(){
        using G=plztv::Gallery;
        if(!hasGallery()){gallery={};return;}
        int window=page.albumSource.empty()?G::window:8;
        const int n=int(page.rows.size()),start=(page.pos/window)*window;
        if(galleryGeneration!=generation || gallery.first!=start || gallery.total!=n){
            gallery={};galleryGeneration=generation;
            gallery.album=!page.albumSource.empty();
            gallery.total=n;gallery.first=start;gallery.title=page.title;
            if(page.browse){
                if(!page.browse->summary.empty())gallery.title+="   ·   "+page.browse->summary;
                gallery.kinds=browseKinds(*page.browse);
                gallery.currentKind=page.browse->kind;
            }
            for(int i=start;i<std::min(start+window,n);i++){
                auto &row=page.rows[i];
                auto card=std::make_shared<plztv::Poster>();
                card->title=row.label;card->provider=row.badge;card->subtitle=row.detail;
                if(gallery.album)card->icon=row.kind=="Albums"?"icon_folder_tree":"icon_list_video";
                if(auto v=row.item){
                    card->favorite=v->favorite;card->watched=v->played;
                    if(v->duration>0 && v->resume>0)
                        card->progress=std::min(1.f,float(v->resume)/v->duration);
                }
                gallery.cards.push_back(std::move(card));
            }
        }
        gallery.focus=page.pos;gallery.hint=page.hint;
    }
    void updateGallery(){
        syncGallery();
        if(gallery.cards.empty() || overlay || *pendingPosters>=2)return;
        int n=int(gallery.cards.size());
        for(int i=0;i<n;i++){
            int slot=(gallery.focus-gallery.first+i)%n;
            auto &card=gallery.cards[slot];
            if(card->requested)continue;
            card->requested=true;
            auto &row=page.rows[gallery.first+slot];
            // One new request per frame. Keep space in the network queue for
            // activation, playback and controller actions.
            if(gallery.album){
                if(row.cover.empty())continue;
                albumPreview(row,card);break;
            }
            if(artwork(row.cover,card,pendingPosters,row.item && row.item->provider=="plex"))break;
        }
    }
    bool galleryInput(uint32_t keys){
        using namespace PadButtons;
        using G=plztv::Gallery;
        if(!page.gallery || reading || mosaic.active)return false;
        if(!page.albumSource.empty() && (keys&Options)){startSlideshow();return true;}
        if(page.browse){
            if(keys&Options){browseMenu();return true;}
            if(keys&TouchPad){search();return true;}
            if(keys&(L2|R2)){cycleKind(keys&L2?-1:1);return true;}
        }
        if(page.rows.empty())return false;
        if(keys&Triangle){catalogList=!catalogList;save();return true;}
        if(!hasGallery())return false;
        int columns=page.albumSource.empty()?G::columns:4;
        int &pos=page.pos,last=int(page.rows.size())-1;
        if(keys&Left)pos=std::max(0,pos-1);
        if(keys&Right)pos=std::min(last,pos+1);
        if((keys&Up) && pos>=columns)pos-=columns;
        if((keys&Down) && pos/columns<last/columns)pos=std::min(last,pos+columns);
        if(keys&L1)pos=std::max(0,pos-2*columns);
        if(keys&R1)pos=std::min(last,pos+2*columns);
        if(keys&Cross){Action fn=page.rows[pos].choose;fn();}
        return true;
    }
