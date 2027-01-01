// SPDX-License-Identifier: GPL-3.0-or-later
// Read only children of this record. A self-closing record has no Media
// or Image and must never borrow art or dimensions from the next title.
static void plz_plex_poster(evo_provider_item_t *it,const char *open_end,const char *end){
    if(open_end[-1]=='/')return;
    int depth=0;
    for(const char *p=open_end+1;p<end;){
        const char *tag=memchr(p,'<',(size_t)(end-p));
        if(!tag || end-tag<3)return;
        const char *close=memchr(tag,'>',(size_t)(end-tag));
        if(!close)return;
        if(tag[1]=='/'){
            if(!depth)return;
            --depth;
        }else{
            if(close-tag>=7 && !memcmp(tag,"<Media ",7)){
                char value[16]={0};
                plex_xml_attribute(tag+7,close,"height",value,sizeof value);
                if(*value && strlen(value)<=5 && !value[strspn(value,"0123456789")]){
                    int height=atoi(value);
                    if(height>it->plz_height && height<=16384)it->plz_height=height;
                }
            }else if(close-tag>=7 && !memcmp(tag,"<Image ",7)){
                char type[40]={0},path[256]={0};
                plex_xml_attribute(tag+7,close,"type",type,sizeof type);
                plex_xml_attribute(tag+7,close,"url",path,sizeof path);
                if(!strcmp(type,"clearLogo") && !strncmp(path,"/library/metadata/",18) &&
                   strlen(path)<sizeof it->plz_logo && !strstr(path,"..") && !strpbrk(path,"?#"))
                    strcpy(it->plz_logo,path);
            }
            if(close[-1]!='/' && ++depth>16)return;
        }
        p=close+1;
    }
}
