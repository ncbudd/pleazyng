"""Bind OpenAGC server credentials to the active Pleazyng profile."""
from pathlib import Path


def replace_section(path: Path, start: str, end: str, replacement: str) -> None:
    data = path.read_text()
    if data.count(start) != 1 or data.count(end) != 1:
        raise ValueError(f"Unsupported {path.name} credential section")
    begin = data.index(start)
    finish = data.index(end, begin + len(start))
    path.write_text(data[:begin] + replacement + data[finish:])


def replace_count(path: Path, needle: str, replacement: str, count: int) -> None:
    data = path.read_text()
    if data.count(needle) != count:
        raise ValueError(f"Unsupported {path.name} credential callbacks")
    path.write_text(data.replace(needle, replacement))


def wire(app: Path, replace) -> None:
    plex = app / "addons/src/provider_plex.c"
    replace(plex, '#include "evo_data_path.h"',
            '#include "evo_data_path.h"\n#include "pleazyng/profile_credentials.h"')
    replace(plex, 'static char token[1024];\n',
            'static char token[1024];\nstatic unsigned pleazyng_profile_generation;\n'
            'static int plz_plex_direct;\nstatic void plz_restore_direct(char *base);\n'
            'static void plz_clear_servers(void);\n')
    replace_section(plex, "static void save_token(void) {", "static void plex_shutdown(void)", r'''static int save_token(void) {
    return token[0]
        ? pleazyng_profile_credentials_write("plex", token, strlen(token))
        : pleazyng_profile_credentials_remove("plex");
}
static int plex_init(void) {
    ++pleazyng_profile_generation;
    plz_clear_servers();
    plex_qc_cancel();
    token[0] = 0;
    char stored[sizeof token];
    const int loaded = pleazyng_profile_credentials_read(
        "plex", "plex.conf", NULL, stored, sizeof stored);
    if (loaded < 0) {
        token[0] = 0;
        EVO_LOGW("plex", "profile credential could not be opened; sign in again");
        return 0;
    }
    if (loaded > 0) {
        if (!strncmp(stored,"PMS1\n",5)) plz_restore_direct(stored+5);
        else {
            stored[strcspn(stored,"\r\n")]=0;
            memcpy(token,stored,strlen(stored)+1);
            if (*token && !*plex_device_header) load_plex_device();
        }
        memset(stored,0,sizeof stored);
    }
    return 0;
}
''')

    replace_count(plex, 'return token[0] != 0;', 'return token[0] != 0 || plz_plex_direct;', 2)
    replace(plex, '#include "pleazyng/plex_identity.h"',
            '#include "pleazyng/plex_identity.h"\n#include "pleazyng/plex_direct.h"')
    replace(plex, 'static void plex_sign_out(void) { plz_clear_servers();',
            'static void plex_sign_out(void) { ++pleazyng_profile_generation; plz_clear_servers();')
    replace_count(plex, '!server->access_token[0]', '(!server->access_token[0] && !plz_plex_direct)', 5)
    # Never fall through to plex.tv discovery for an unknown direct server.
    marker = '    plex_catalog_ctx_t *ctx ='
    data = plex.read_text()
    at = data.index(marker, data.index('static int plex_list_catalog('))
    plex.write_text(data[:at] +
                    '    if (plz_plex_direct) return parent_id && *parent_id ? -1 : plz_direct_root(cb,ud);\n\n' +
                    data[at:])
    # Absolute artwork must have a matching origin, including the port.
    replace(plex, 'if (strstr(thumb, server->uri) && !strstr(thumb, "X-Plex-Token")) {',
            'size_t base_len=strlen(server->uri);\n'
            '        if (base_len && !strncmp(thumb,server->uri,base_len) && thumb[base_len]==\'/\' && '
            '!strstr(thumb, "X-Plex-Token")) {')

    # Provider callbacks may outlive a profile switch. Fence their response
    # before it can repopulate the old profile's Plex server cache or call a
    # consumer that now belongs to another profile.
    replace(plex, '''    char plz_host[160];

    int page;
} plex_catalog_ctx_t;''', '''    char plz_host[160];
    unsigned generation;

    int page;
} plex_catalog_ctx_t;''')
    replace(plex, '''    char plz_host[160];
    char rating_key[64];
} plex_resolve_ctx_t;''', '''    char plz_host[160];
    unsigned generation;
    char rating_key[64];
} plex_resolve_ctx_t;''')
    replace(plex, '''    char plz_host[160];
} plex_panel_ctx_t;''', '''    char plz_host[160];
    unsigned generation;
} plex_panel_ctx_t;''')

    catalog_alloc = '''plex_catalog_ctx_t *ctx =
        (plex_catalog_ctx_t *)calloc(1, sizeof *ctx);

    if (!ctx)
        return -1;
'''
    replace_count(plex, catalog_alloc, catalog_alloc +
                  '    ctx->generation = pleazyng_profile_generation;\n', 3)
    replace(plex, '''plex_resolve_ctx_t *ctx =
        (plex_resolve_ctx_t *)calloc(1, sizeof *ctx);

    if (!ctx)
        return -2;
''', '''plex_resolve_ctx_t *ctx =
        (plex_resolve_ctx_t *)calloc(1, sizeof *ctx);

    if (!ctx)
        return -2;
    ctx->generation = pleazyng_profile_generation;
''')
    replace(plex, '''plex_panel_ctx_t *ctx = (plex_panel_ctx_t *)calloc(1, sizeof *ctx);
    if (!ctx) return -2;
''', '''plex_panel_ctx_t *ctx = (plex_panel_ctx_t *)calloc(1, sizeof *ctx);
    if (!ctx) return -2;
    ctx->generation = pleazyng_profile_generation;
''')

    for callback in ("plex_on_libraries", "plex_on_media_items", "plex_on_resolve",
                     "plex_on_panel_details"):
        data = plex.read_text()
        begin = data.index(f"static void {callback}(")
        marker = "    if(!ctx)return;\n"
        position = data.index(marker, begin)
        data = data[:position] + marker + (
            "    if(ctx->generation != pleazyng_profile_generation){free(ctx);return;}\n"
        ) + data[position + len(marker):]
        plex.write_text(data)

    data = plex.read_text()
    begin = data.index("static void plex_on_resources(")
    marker = "    plex_catalog_ctx_t *ctx = (plex_catalog_ctx_t *)ud;\n"
    position = data.index(marker, begin)
    data = data[:position] + marker + (
        "    if(!ctx)return;\n"
        "    if(ctx->generation != pleazyng_profile_generation){free(ctx);return;}\n"
    ) + data[position + len(marker):]
    plex.write_text(data)

    # connectors.py supplies cancellation serials to Plex pairing and server
    # sign-in. Preserve those guards while making the store profile-owned.
    pairing = app / "include/pleazyng/plex_pairing.h"
    replace(pairing,
            '''            plz_clear_servers();
            memcpy(token,value,strlen(value)+1);
            save_token();
            evo_provider_set_enabled("plex",1);
            state=1;message="Plex account linked";''',
            '''            plz_clear_servers();
            memcpy(token,value,strlen(value)+1);
            if (save_token() == 0) {
                evo_provider_set_enabled("plex",1);
                state=1;message="Plex account linked";
            } else {
                token[0]=0;
                state=-1;message="Could not save the Plex sign-in on this console";
            }''')

    emby = app / "addons/src/addon_emby.c"
    replace(emby, '#include "evo_data_path.h"',
            '#include "evo_data_path.h"\n#include "pleazyng/profile_credentials.h"\n#include <openssl/crypto.h>')
    replace_section(emby, "int ms_load(ms_client_t *c)", "int ms_is_configured(ms_client_t *c)", r'''int ms_load(ms_client_t *c)
{
    pleazyng_ms_cancel(c);
    emby_config_t *g = &c->cfg;
    char name[sizeof g->server_name];
    snprintf(name, sizeof name, "%s", c->kind == MS_EMBY ? "Emby Server" : "Jellyfin");
    memset(g, 0, sizeof *g);
    g->port = 8096;
    snprintf(g->server_name, sizeof g->server_name, "%s", name);

    char data[8193] = {0};
    const char *provider = c->kind == MS_JELLYFIN ? "jellyfin" : "emby";
    int loaded = pleazyng_profile_credentials_read(provider, c->conf, c->usb_conf, data, sizeof data);
    if (loaded < 0) {
        OPENSSL_cleanse(data, sizeof data);
        ms_make_device_id(g);
        PROV_WARN("%s: profile credential could not be opened; sign in again", MS_TAG(c));
        return 0;
    }
    if (loaded > 0) {
        char *line = data;
        while (*line) {
            char *end = strpbrk(line, "\r\n");
            if (end) {
                *end++ = '\0';
                while (*end == '\r' || *end == '\n') ++end;
            }
            char *next = end ? end : line + strlen(line);
            const char *v = strchr(line, '=');
            if (v) {
                ++v;
                if      (!strncmp(line, "host=", 5))         snprintf(g->host, sizeof g->host, "%s", v);
                else if (!strncmp(line, "port=", 5))         { g->port = atoi(v); if (g->port <= 0 || g->port > 65535) g->port = 8096; }
                else if (!strncmp(line, "username=", 9))     snprintf(g->username, sizeof g->username, "%s", v);
                else if (!strncmp(line, "token=", 6))        snprintf(g->token, sizeof g->token, "%s", v);
                else if (!strncmp(line, "user_id=", 8))      snprintf(g->user_id, sizeof g->user_id, "%s", v);
                else if (!strncmp(line, "server_name=", 12)) snprintf(g->server_name, sizeof g->server_name, "%s", v);
                else if (!strncmp(line, "https=", 6))        g->use_https = atoi(v) ? true : false;
                else if (!strncmp(line, "path=", 5))         snprintf(g->path, sizeof g->path, "%s", v);
                else if (!strncmp(line, "transcode=", 10))   g->transcode = atoi(v) ? 1 : 0;
                else if (!strncmp(line, "device_id=", 10))   snprintf(g->device_id, sizeof g->device_id, "%s", v);
            }
            line = next;
        }
    }
    OPENSSL_cleanse(data, sizeof data);
    const bool had_id = g->device_id[0] != 0;
    ms_make_device_id(g);
    g->is_connected = g->token[0] && g->user_id[0];
    if (!had_id && g->host[0]) ms_save(c);
    return 0;
}

int ms_save(ms_client_t *c)
{
    emby_config_t *g = &c->cfg;
    char data[8193];
    int length = snprintf(data, sizeof data,
        "host=%s\nport=%d\nusername=%s\ntoken=%s\nuser_id=%s\nserver_name=%s\nhttps=%d\npath=%s\ndevice_id=%s\ntranscode=%d\n",
        g->host, g->port, g->username, g->token, g->user_id, g->server_name,
        g->use_https ? 1 : 0, g->path, g->device_id, g->transcode);
    if (length < 0 || (size_t)length >= sizeof data) { OPENSSL_cleanse(data, sizeof data); return -1; }
    const char *provider = c->kind == MS_JELLYFIN ? "jellyfin" : "emby";
    int result = pleazyng_profile_credentials_write(provider, data, (size_t)length);
    OPENSSL_cleanse(data, sizeof data);
    return result;
}

''')
    replace(emby, "    c->cfg.is_connected = false;\n    ms_save(c);", "    c->cfg.is_connected = false;\n    if (ms_save(c) != 0) PROV_ERR(\"%s: sign-out could not be saved\", MS_TAG(c));")
    replace_section(emby, "int ms_set_source(ms_client_t *c, const char *value)", "/* ------------------------------------------------------------------------- */\n/* Requests", r'''int ms_set_source(ms_client_t *c, const char *value)
{
    pleazyng_ms_cancel(c);
    emby_config_t previous = c->cfg;
    if (!value || !value[0]) {
        const char *provider = c->kind == MS_JELLYFIN ? "jellyfin" : "emby";
        int result = pleazyng_profile_credentials_remove(provider);
        if (result == 0) memset(&c->cfg, 0, sizeof c->cfg);
        return result;
    }
    char host[128];
    int port = 8096, tls = 0;
    if (evo_provider_parse_web_source(value, host, sizeof host, &port, &tls, 8096) != 0)
        return -1;
    snprintf(c->cfg.host, sizeof c->cfg.host, "%s", host);
    c->cfg.port = port;
    c->cfg.use_https = tls ? true : false;
    c->cfg.path[0] = '\0';
    const char *s = strstr(value, "://");
    s = s ? s + 3 : value;
    const char *slash = strchr(s, '/');
    if (slash) {
        size_t n = strcspn(slash, "?# ");
        while (n > 0 && slash[n - 1] == '/') n--;
        if (n > 0 && n < sizeof c->cfg.path)
            snprintf(c->cfg.path, sizeof c->cfg.path, "%.*s", (int)n, slash);
    }
    c->cfg.token[0] = '\0';
    c->cfg.user_id[0] = '\0';
    c->cfg.is_connected = false;
    if (ms_save(c) != 0) { c->cfg = previous; return -1; }
    return 0;
}

/* ------------------------------------------------------------------------- */
/* Requests                                                                  */
/* ------------------------------------------------------------------------- */
''')

    replace(emby, "            ms_save(c);\n            good = 1;\n            msg = \"Signed in\";", """            if (ms_save(c) == 0) {
                good = 1;
                msg = "Signed in";
            } else {
                c->cfg.token[0] = '\\0';
                c->cfg.user_id[0] = '\\0';
                c->cfg.is_connected = false;
                msg = "Could not save this sign-in on the console";
            }""")
    replace(emby, "        ms_save(c);\n        good = 1;\n", """        if (ms_save(c) == 0) { good = 1; msg = "Signed in"; }
        else {
            c->cfg.token[0] = '\\0';
            c->cfg.user_id[0] = '\\0';
            c->cfg.is_connected = false;
            msg = "Could not save this sign-in on the console";
        }
""")
    replace(emby, "    int good = 0;\n    cJSON *root = (ok && status == 200 && body) ? cJSON_ParseWithLength(body,len) : NULL;", "    int good = 0;\n    const char *msg = \"The server refused the approved code\";\n    cJSON *root = (ok && status == 200 && body) ? cJSON_ParseWithLength(body,len) : NULL;")
    replace(emby, "    if (x->poll_cb) x->poll_cb(good ? 1 : -1, good ? \"Signed in\" : \"The server refused the approved code\", x->ud);", "    if (x->poll_cb) x->poll_cb(good ? 1 : -1, msg, x->ud);")
    replace(emby, "        ms_save(c);\n        if (cb) cb(1, c->cfg.transcode ?", """        if (ms_save(c) != 0) {
            c->cfg.transcode = !c->cfg.transcode;
            if (cb) cb(0, "Could not save this setting on the console", ud);
            return -1;
        }
        if (cb) cb(1, c->cfg.transcode ?""")
