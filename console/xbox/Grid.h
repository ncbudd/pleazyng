// SPDX-License-Identifier: GPL-3.0-or-later
// Inside App. The system player owns a separate session for each pane.
    struct Tile {
        S title;
        SourceLink src;
        bool converted{};
        MediaPlayer player{nullptr};
        MediaPlayerElement view{nullptr};
        Button button{nullptr};
    };
    std::vector<Tile> tiles;
    Grid grid{nullptr};
    bool picking{};
    int zoom{-1}, audible{-1};
    void addTile(S title, SourceLink src) {
        if(tiles.size()>=4){status.Text(L"Four panes selected. Open multiview or clear the selection.");return;}
        auto c=probe();c.automatic=automatic.IsOn();c.server=!src.fallback.empty();
        auto route=select(src.info,c);
        bool convert=route==Path::convert||route==Path::reshape||src.original.empty();
        if(route==Path::unavailable || (convert&&!c.server)||src.info.audio) {
            status.Text(L"Select a compatible video source.");return;
        }
        tiles.push_back({title,src,convert});
        status.Text(title+L" added   •   "+std::to_wstring(tiles.size())+L" of 4");

    }
    void tileControls() {
        button(picking?L"Selecting panes  •  Return to single playback":L"Multiview  •  Select titles for up to four panes",[this]{
            picking=!picking;
            if(history.empty())refreshHome();else browse(history.back(),false);
        });
        button(L"Start multiview",[this]{openGrid();});
        button(L"Clear panes",[this]{tiles.clear();status.Text(L"Selection cleared.");});
    }
    void closeGrid() {
        endTiming(false);
        ++generation;
        for(auto &pane:tiles) {
            try {
                if(pane.view)pane.view.SetMediaPlayer(nullptr);
                if(pane.player)pane.player.Close();
            }catch(...) {}
            pane.view=nullptr;pane.player=nullptr;pane.button=nullptr;
        }
        if(grid) {
            uint32_t i;
            if(root.Children().IndexOf(grid,i))root.Children().RemoveAt(i);
        }
        grid=nullptr;zoom=audible=-1;picking=false;
        scroll.Visibility(Visibility::Visible);page.IsHitTestVisible(true);
        if(!channels.empty())listChannels(0);else if(history.empty())refreshHome();else browse(history.back(),false);
    }
    void layoutTiles(int index,bool expand) {
        if(!grid||index<0||size_t(index)>=tiles.size())return;
        audible=index;
        zoom=expand?(zoom==index?-1:index):-1;
        for(size_t i=0;i<tiles.size();++i) {
            auto &t=tiles[i];auto btn=t.button;
            bool big=int(i)==zoom;
            btn.Visibility(zoom<0||big?Visibility::Visible:Visibility::Collapsed);
            Grid::SetRow(btn,big?0:int(i/2));Grid::SetColumn(btn,big?0:int(i%2));
            Grid::SetColumnSpan(btn,big?2:1);Grid::SetRowSpan(btn,big||tiles.size()==2?2:1);
            if(t.player)t.player.IsMuted(int(i)!=index);
            btn.BorderBrush(Media::SolidColorBrush(int(i)==index?Windows::UI::Color{255,91,223,187}:Windows::UI::Color{255,20,26,34}));
        }
    }
    void startTile(unsigned index,uint64_t id) {
        auto &tile=tiles.at(index);
        if(tile.player){tile.view.SetMediaPlayer(nullptr);tile.player.Close();}
        tile.player=MediaPlayer();
        tile.player.AutoPlay(false);
        tile.player.IsMuted(int(index)!=audible);
        tile.player.CommandManager().IsEnabled(false);
        auto dispatch=root.Dispatcher();
        tile.player.MediaFailed([this,dispatch,index,id](MediaPlayer const& sender,auto const&){
            dispatch.RunAsync(CoreDispatcherPriority::Normal,[this,index,id,sender]{
                if(id!=generation||!grid||index>=tiles.size()||tiles[index].player!=sender)return;
                auto &t=tiles[index];
                try {
                    if(!t.converted&&!t.src.fallback.empty()) {
                        t.converted=true;startTile(index,id);return;
                    }
                    t.button.Content(label(t.title+L"   •   Playback unavailable",18));
                }catch(...) {}
            });
        });
        tile.view.SetMediaPlayer(tile.player);
        tile.player.Source(MediaPlaybackItem(Windows::Media::Core::MediaSource::CreateFromUri(
            Uri(tile.converted?tile.src.fallback:tile.src.original))));
        tile.player.Play();
    }
    void openGrid() {
        if(tiles.size()<2){status.Text(L"Select at least two videos or channels first.");return;}
        auto id=++generation;
        try {
            grid=Grid();
            grid.Background(Media::SolidColorBrush(Windows::UI::Color{255,8,10,14}));
            for(int n=0;n<2;n++) {grid.RowDefinitions().Append(RowDefinition());grid.ColumnDefinitions().Append(ColumnDefinition());}
            RowDefinition footer;footer.Height(GridLength{54,GridUnitType::Pixel});grid.RowDefinitions().Append(footer);
            auto hint=label(L"    D-pad  Select audio        A  Enlarge or restore        B  Close multiview",18);
            Grid::SetRow(hint,2);Grid::SetColumnSpan(hint,2);grid.Children().Append(hint);
            for(unsigned i=0;i<tiles.size();++i) {
                auto &t=tiles[i];t.button=Button();t.view=MediaPlayerElement();t.view.AutoPlay(false);
                t.view.AreTransportControlsEnabled(false);t.view.IsHitTestVisible(false);
                t.button.Padding({0,0,0,0});t.button.BorderThickness({3,3,3,3});
                t.button.HorizontalAlignment(HorizontalAlignment::Stretch);t.button.VerticalAlignment(VerticalAlignment::Stretch);
                t.button.HorizontalContentAlignment(HorizontalAlignment::Stretch);
                t.button.VerticalContentAlignment(VerticalAlignment::Stretch);
                t.button.Content(t.view);grid.Children().Append(t.button);
                t.button.Click([this,i,id](auto const&,auto const&){if(id==generation)layoutTiles(i,true);});
                t.button.GotFocus([this,i,id](auto const&,auto const&){if(id==generation&&audible!=int(i))layoutTiles(i,false);});
            }
            layoutTiles(0,false);
            scroll.Visibility(Visibility::Collapsed);page.IsHitTestVisible(false);
            root.Children().Append(grid);tiles.front().button.Focus(FocusState::Programmatic);
            for(unsigned i=0;i<tiles.size();++i)startTile(i,id);
            beginTiming();
        } catch (...) {closeGrid();status.Text(L"Cannot allocate the video panes. Try fewer streams.");}
    }
