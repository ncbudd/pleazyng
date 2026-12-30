// SPDX-License-Identifier: GPL-3.0-or-later
// Included inside App. Only an explicit save puts a token into Credential Locker.
    static constexpr wchar_t vaultResource[]=L"Pleazyng.Console.v1";
    void saveProfile() {
        if(token.empty() || origin.empty())return;
        try {
            using namespace Windows::Security::Credentials;
            JsonObject data;
            data.SetNamedValue(L"origin",JsonValue::CreateStringValue(origin));
            data.SetNamedValue(L"token",JsonValue::CreateStringValue(token));
            data.SetNamedValue(L"user",JsonValue::CreateStringValue(user));
            data.SetNamedValue(L"plex",JsonValue::CreateBooleanValue(plex));
            S label=(plex?L"Plex":provider.SelectedIndex()==1?L"Emby":L"Jellyfin")+S(L"  •  ")+S(Uri(origin).Host());
            if(!user.empty())label+=L"  •  "+user.substr(0,8);
            PasswordVault().Add(PasswordCredential(vaultResource,label,data.Stringify()));
            status.Text(L"Saved on this account. Use Saved libraries to reconnect or forget.");
        }catch(...){status.Text(L"Credential Locker could not save this library.");}
    }
    void profiles() {
        using namespace Windows::Security::Credentials;
        ++generation;pairing=true;clear(L"Saved libraries");
        button(L"‹  Back",[this]{home();}).Focus(FocusState::Programmatic);
        try {
            auto list=PasswordVault().FindAllByResource(vaultResource);
            for(auto const& item:list) {
                auto key=item.UserName();
                button(S(key),[this,key]{
                    auto item=Windows::Security::Credentials::PasswordVault().Retrieve(vaultResource,key);
                    item.RetrievePassword();
                    auto data=JsonObject::Parse(item.Password());
                    auto host=str(data,L"origin");
                    address(host);
                    plex=flag(data,L"plex");token=str(data,L"token");user=str(data,L"user");origin=host;
                    pairing=false;history.clear();browse({L"",L"Libraries"});
                });
                button(L"Forget "+S(key),[this,key]{
                    Windows::Security::Credentials::PasswordVault vault;
                    vault.Remove(vault.Retrieve(vaultResource,key));profiles();
                });
            }
        }catch(...){append(label(L"Open a library, then choose Save this connection to keep it here."));}
    }

    struct Book {
        Windows::Data::Pdf::PdfDocument pdf{nullptr};
        Windows::Storage::Streams::IBuffer bytes{nullptr};
        std::unique_ptr<PlzBook> index;
        std::vector<size_t> pages;
        std::string text;
        S title,key;
        unsigned part{},count{},offset{};
        bool large{},rtl{};
    };
    std::shared_ptr<Book> book;
    void savePlace() {
        if(!book)return;
        try {
            auto prefs=ApplicationData::Current().LocalSettings().Values();
            uint64_t pos=(uint64_t(book->part)<<32)|book->offset;
            prefs.Insert(book->key,box_value(pos));
            prefs.Insert(L"largePrint",box_value(book->large));
            prefs.Insert(L"rtl",box_value(book->rtl));
        } catch (...) {}
    }
    void closeBook() {
        ++generation;savePlace();book.reset();pairing=false;
        if(history.empty())home();else browse(history.back(),false);
    }
    fire_and_forget readBook(Entry e={}) {
        auto id=++generation;
        try {
            auto b=std::make_shared<Book>();
            S ext;
            if(e.id.empty()) {
                Pickers::FileOpenPicker picker;
                for(auto s:{L".txt",L".epub",L".cbz",L".pdf"})picker.FileTypeFilter().Append(s);
                auto file=co_await picker.PickSingleFileAsync();
                if(!file||id!=generation)co_return;
                auto properties=co_await file.GetBasicPropertiesAsync();
                if(properties.Size()>PLZ_BOOK_CAP)throw hresult_invalid_argument();
                b->title=S(file.DisplayName());ext=lower(S(file.FileType()));
                b->bytes=co_await FileIO::ReadBufferAsync(file);
            } else {
                HttpRequestMessage req(HttpMethod::Get(),Uri(origin+L"/Items/"+encode(e.id)+L"/Download"));
                req.Headers().Insert(L"X-Emby-Token",token);
                auto res=co_await client.SendRequestAsync(req,HttpCompletionOption::ResponseHeadersRead);
                res.EnsureSuccessStatusCode();
                auto input=co_await res.Content().ReadAsInputStreamAsync();
                Windows::Storage::Streams::DataWriter writer;
                while(id==generation) {
                    using namespace Windows::Storage::Streams;
                    auto chunk=co_await input.ReadAsync(Buffer(65536),65536,InputStreamOptions::Partial);
                    if(!chunk.Length())break;
                    if(chunk.Length()>PLZ_BOOK_CAP-writer.UnstoredBufferLength())throw hresult_invalid_argument();
                    writer.WriteBuffer(chunk);
                }
                b->bytes=writer.DetachBuffer();b->title=e.title;ext=e.extension;
            }
            if(id!=generation)co_return;
            auto n=b->bytes.Length();
            if(!n||n>PLZ_BOOK_CAP)throw hresult_invalid_argument();
            auto data=b->bytes.data();
            if(n>4&&!memcmp(data,"%PDF-",5))ext=L".pdf";
            if(ext==L".pdf") {
                Windows::Storage::Streams::InMemoryRandomAccessStream stream;
                co_await stream.WriteAsync(b->bytes);stream.Seek(0);
                b->pdf=co_await Windows::Data::Pdf::PdfDocument::LoadFromStreamAsync(stream);
                b->count=b->pdf.PageCount();
            } else {
                b->index=std::make_unique<PlzBook>();
                auto name=to_string(hstring(ext));
                if(!plz_book_open(b->index.get(),name.c_str(),data,n))throw hresult_invalid_argument();
                b->count=b->index->count;
            }
            if(!b->count||id!=generation)co_return;
            b->key=L"read-"+std::to_wstring(plz_book_id(data,n));
            auto prefs=ApplicationData::Current().LocalSettings().Values();
            if(prefs.HasKey(b->key)) {
                auto pos=unbox_value_or<uint64_t>(prefs.Lookup(b->key),0);
                b->part=std::min(b->count-1,unsigned(pos>>32));b->offset=unsigned(pos);
            }
            b->large=prefs.HasKey(L"largePrint")&&unbox_value_or<bool>(prefs.Lookup(L"largePrint"),false);
            b->rtl=prefs.HasKey(L"rtl")&&unbox_value_or<bool>(prefs.Lookup(L"rtl"),false);
            book=b;pairing=true;showPage();
        } catch (...) {if(id==generation)status.Text(L"Cannot open this book. Choose a supported, unencrypted book under 128 MiB.");}
    }
    void turn(int dir) {
        if(!book)return;
        auto &b=*book;
        if(!b.pages.empty() && ((dir<0&&b.offset)||(dir>0&&b.offset+1<b.pages.size())))b.offset+=dir;
        else if((dir>0&&b.part+1<b.count)||(dir<0&&b.part)) {
            b.part+=dir;b.offset=dir<0?UINT32_MAX:0;b.pages.clear();b.text.clear();
        } else return;
        showPage();
    }
    fire_and_forget showPage(size_t anchor=SIZE_MAX) {
        auto b=book;auto id=++generation;
        try {
            clear(b->title+L"     "+std::to_wstring(b->part+1)+L" / "+std::to_wstring(b->count));
            button(L"‹  Save and close",[this]{closeBook();});
            StackPanel actions;actions.Orientation(Orientation::Horizontal);
            auto control=[this,actions](S text,std::function<void()> fn) {
                auto btn=button(text,fn);page.Children().RemoveAtEnd();actions.Children().Append(btn);return btn;
            };
            control(b->rtl?L"Next":L"Previous",[this,b]{turn(b->rtl?1:-1);});
            auto advance=control(b->rtl?L"Previous":L"Next",[this,b]{turn(b->rtl?-1:1);});
            control(b->rtl?L"Right to left":L"Left to right",[this,b]{b->rtl=!b->rtl;showPage();});
            control(b->large?L"Standard size":L"Large print",[this,b]{
                size_t at=b->pages.empty()?0:b->pages[b->offset];
                b->large=!b->large;
                b->pages.clear();showPage(at);
            });
            append(actions);advance.Focus(FocusState::Programmatic);
            using namespace Windows::Storage::Streams;
            InMemoryRandomAccessStream stream;
            if(b->pdf) {
                auto pageObject=b->pdf.GetPage(b->part);
                Windows::Data::Pdf::PdfPageRenderOptions options;
                auto size=pageObject.Size();
                auto scale=(b->large?2600.:1800.)/std::max(size.Width,size.Height);
                if(!std::isfinite(scale)||scale<=0)throw hresult_invalid_argument();
                options.DestinationWidth(std::max(1u,unsigned(scale*size.Width)));
                options.DestinationHeight(std::max(1u,unsigned(scale*size.Height)));
                co_await pageObject.RenderToStreamAsync(stream,options);pageObject.Close();
            } else {
                auto index=b->index.get();
                if(index->comic || b->pages.empty()) {
                    std::unique_ptr<uint8_t,decltype(&free)> part(plz_unzip(index,&index->leaf[b->part]),free);
                    if(!part)throw hresult_invalid_argument();
                    if(index->comic) {
                        auto n=index->leaf[b->part].length;
                        DataWriter writer;writer.WriteBytes(array_view<const uint8_t>(part.get(),part.get()+n));
                        co_await stream.WriteAsync(writer.DetachBuffer());
                    } else {
                        auto t=(char*)part.get();
                        if(!index->plain)plz_readable(t);
                        b->text=t;
                        size_t pos=0;
                        do {
                            b->pages.push_back(pos);
                            for(int row=0;row<(b->large?12:17)&&pos<b->text.size();++row)
                                pos+=plz_line(t+pos,b->large?60:84);
                        } while(pos<b->text.size());
                        if(anchor!=SIZE_MAX)b->offset=unsigned(std::upper_bound(b->pages.begin(),b->pages.end(),anchor)-b->pages.begin()-1);
                        b->offset=std::min(b->offset,unsigned(b->pages.size()-1));
                    }
                }
                if(!index->comic) {
                    auto start=b->pages[b->offset];
                    auto end=b->offset+1<b->pages.size()?b->pages[b->offset+1]:b->text.size();
                    append(label(S(to_hstring(b->text.substr(start,end-start))),b->large?30:22));
                    append(label(L"Page "+std::to_wstring(b->offset+1)+L" of "+std::to_wstring(b->pages.size()),16));
                    savePlace();co_return;
                }
            }
            if(id!=generation)co_return;
            stream.Seek(0);
            Media::Imaging::BitmapImage bitmap;bitmap.DecodePixelWidth(b->large?2200:1400);
            co_await bitmap.SetSourceAsync(stream);
            if(id!=generation)co_return;
            Image picture;picture.Source(bitmap);picture.Stretch(Media::Stretch::Uniform);
            picture.Height(std::max(300.,root.ActualHeight()-(b->large?0:340)));append(picture);savePlace();
        } catch (...) {if(id==generation)status.Text(L"Unable to render this page. Try the next one.");}
    }
