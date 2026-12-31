// SPDX-License-Identifier: GPL-3.0-or-later
// Included inside provider_plex.c after plex_identity.h.
#include "plex_address.h"

static int plz_bind_direct(const char *base,const char *id,const char *key,int persist) {
    if (!plz_pms_address(base) || !plz_pms_secret(key) || !id || !*id || strlen(id)>120 ||
        id[strspn(id,"0123456789abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ._-")]) return -1;
    if (persist) {
        if (plex_signed_in()) return -1;
        // One encrypted credential per profile. A direct server token must
        // never become the Plex account token or be sent to Discover.
        char record[960];
        int n=snprintf(record,sizeof record,"PMS1\n%s\n%s\n%s",base,id,key);
        if (n<0 || (size_t)n>=sizeof record ||
            pleazyng_profile_credentials_write("plex",record,(size_t)n)!=0) return -1;
    }
    ++pleazyng_profile_generation;
    plex_qc_cancel();
    plz_clear_servers();
    if (!*plex_device_header) load_plex_device();
    plex_server_t *server=&plex_servers[0];
    snprintf(server->uri,sizeof server->uri,"%s",base);
    snprintf(server->uris[0],sizeof server->uris[0],"%s",base);
    snprintf(server->id,sizeof server->id,"%s",id);
    snprintf(server->access_token,sizeof server->access_token,"%s",key);
    server->uri_count=server->uri_next=1;
    plex_server_count=1;
    plz_plex_direct=1;
    return 0;
}

const char *pleazyng_direct_plex_id(void) {
    return plz_plex_direct && plex_server_count==1 ? plex_servers[0].id : "";
}

int pleazyng_plex_save_address(const char *base,const char *id,const char *key) {
    return plz_bind_direct(base,id,key,1);
}

static void plz_restore_direct(char *base) {
    char *id=strchr(base,'\n');
    if (!id) return;
    *id++=0;
    char *key=strchr(id,'\n');
    if (!key) return;
    *key++=0;
    plz_bind_direct(base,id,key,0);
}

static int plz_direct_root(evo_provider_items_cb cb,void *ud) {
    if (plex_server_count!=1) return -1;
    evo_provider_item_t item;
    evo_provider_item_clear(&item);
    snprintf(item.id,sizeof item.id,"srv:%.120s",plex_servers[0].id);
    snprintf(item.title,sizeof item.title,"%.120s",plex_servers[0].uri+8);
    snprintf(item.subtitle,sizeof item.subtitle,"Plex Media Server");
    item.kind=EVO_MEDIA_FOLDER;
    item.is_folder=1;
    cb(1,&item,1,0,ud);
    return 0;
}
