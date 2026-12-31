// SPDX-License-Identifier: GPL-3.0-or-later
#include <cassert>
#include <cstdio>
#include <cstring>
#include <fstream>
#include <iterator>
#include <string>
#include <sys/stat.h>
#include <unistd.h>

#include "profile_credentials.h"

extern "C" const char *evo_data_path(const char *leaf) { return leaf; }

static std::string readAll(const char *path) {
    std::ifstream file(path, std::ios::binary);
    return std::string(std::istreambuf_iterator<char>(file), std::istreambuf_iterator<char>());
}

static void writeAll(const char *path, const std::string &value) {
    std::ofstream file(path, std::ios::binary | std::ios::trunc);
    assert(file);
    file << value;
    assert(file.good());
}

static int read(const char *provider, char *out, size_t capacity, const char *leaf = nullptr,
                const char *removable = nullptr) {
    return pleazyng_profile_credentials_read(provider, leaf, removable, out, capacity);
}

int main() {
    constexpr const char *profileA = "default";
    constexpr const char *profileB = "11111111111111111111111111111111";
    constexpr const char *profileC = "22222222222222222222222222222222";
    constexpr const char *profileD = "33333333333333333333333333333333";
    constexpr const char *profileE = "44444444444444444444444444444444";
    constexpr const char *profileF = "55555555555555555555555555555555";
    char out[8193] = "not-cleared";

    assert(pleazyng_profile_credentials_set_active_profile(profileA) == 0);
    assert(read("plex", out, sizeof out) == 0);
    assert(pleazyng_profile_credentials_write("plex", "profile-A-token", 15) == 0);
    assert(pleazyng_profile_credentials_has(profileA, "plex") == 1);

    struct stat info{};
    assert(stat("pleazyng-profile-credentials", &info) == 0);
    assert((info.st_mode & 0777) == 0700);
    assert(stat("pleazyng-profile-credential-key.bin", &info) == 0);
    assert((info.st_mode & 0777) == 0600);
    assert(stat("pleazyng-profile-credentials/default.plex.enc", &info) == 0);
    assert((info.st_mode & 0777) == 0600);
    assert(readAll("pleazyng-profile-credentials/default.plex.enc").find("profile-A-token") == std::string::npos);

    assert(pleazyng_profile_credentials_set_active_profile(profileB) == 0);
    assert(read("plex", out, sizeof out) == 0);
    assert(pleazyng_profile_credentials_write("plex", "profile-B-token", 15) == 0);
    assert(read("plex", out, sizeof out) == 1 && std::string(out) == "profile-B-token");

    assert(pleazyng_profile_credentials_set_active_profile(profileA) == 0);
    assert(read("plex", out, sizeof out) == 1 && std::string(out) == "profile-A-token");
    assert(pleazyng_profile_credentials_set_active_profile(profileB) == 0);
    const std::string profileBPath =
        "pleazyng-profile-credentials/11111111111111111111111111111111.plex.enc";
    const std::string profileDPath =
        "pleazyng-profile-credentials/33333333333333333333333333333333.plex.enc";
    writeAll(profileDPath.c_str(), readAll(profileBPath.c_str()));
    assert(chmod(profileDPath.c_str(), 0600) == 0);
    assert(pleazyng_profile_credentials_set_active_profile(profileD) == 0);
    assert(read("plex", out, sizeof out) == -1);
    assert(std::remove(profileDPath.c_str()) == 0);
    assert(pleazyng_profile_credentials_set_active_profile(profileB) == 0);
    assert(pleazyng_profile_credentials_remove("plex") == 0);
    assert(pleazyng_profile_credentials_has(profileB, "plex") == 0);
    assert(pleazyng_profile_credentials_set_active_profile(profileA) == 0);
    assert(read("plex", out, sizeof out) == 1 && std::string(out) == "profile-A-token");

    assert(pleazyng_profile_credentials_set_active_profile(profileC) == 0);
    assert(pleazyng_profile_credentials_is_active(profileC));
    assert(!pleazyng_profile_credentials_is_active(profileA));
    for(auto name:{"trakt","opensubsonic"}){
        assert(pleazyng_profile_credentials_write(name,"scoped-token",12)==0);
        assert(read(name,out,sizeof out)==1 && std::string(out)=="scoped-token");
        auto path=std::string("pleazyng-profile-credentials/")+profileC+"."+name+".enc";
        assert(readAll(path.c_str()).find("scoped-token")==std::string::npos);
    }
    writeAll("emby.conf", "host=old.example\ntoken=legacy-secret\nuser_id=legacy-user\n");
    assert(read("emby", out, sizeof out, "emby.conf") == 1);
    assert(std::string(out).find("legacy-secret") != std::string::npos);
    assert(access("emby.conf", F_OK) != 0);
    assert(pleazyng_profile_credentials_has(profileC, "emby") == 1);
    assert(readAll("pleazyng-profile-credentials/22222222222222222222222222222222.emby.enc")
               .find("legacy-secret") == std::string::npos);

    assert(pleazyng_profile_credentials_set_active_profile(profileD) == 0);
    writeAll("emby.conf", "host=must-not-inherit.example\ntoken=second-legacy-token\n");
    assert(read("emby", out, sizeof out, "emby.conf") == 0);
    assert(read("trakt",out,sizeof out)==0 && read("opensubsonic",out,sizeof out)==0);
    assert(pleazyng_profile_credentials_purge_profile(profileC) == 0);
    assert(pleazyng_profile_credentials_has(profileC,"trakt")==0);
    assert(pleazyng_profile_credentials_has(profileC,"opensubsonic")==0);
    assert(pleazyng_profile_credentials_has(profileC, "emby") == 0);
    assert(read("emby", out, sizeof out, "emby.conf") == 0);
    assert(access("emby.conf", F_OK) != 0);

    const std::string usbConfig = "usb-emby.conf";
    writeAll(usbConfig.c_str(), "host=usb.example\ntoken=usb-secret\n");
    assert(pleazyng_profile_credentials_set_active_profile(profileE) == 0);
    assert(read("jellyfin", out, sizeof out, "jellyfin.conf", usbConfig.c_str()) == 1);
    assert(std::string(out).find("usb-secret") != std::string::npos);
    assert(access(usbConfig.c_str(), F_OK) == 0);
    writeAll("jellyfin.conf", "host=legacy.example\ntoken=old-plaintext\n");
    assert(pleazyng_profile_credentials_write("jellyfin", "replacement-token", 17) == 0);
    assert(access("jellyfin.conf", F_OK) != 0 && access(usbConfig.c_str(), F_OK) == 0);
    assert(read("jellyfin", out, sizeof out) == 1 && std::string(out) == "replacement-token");
    assert(pleazyng_profile_credentials_set_active_profile(profileF) == 0);
    assert(read("jellyfin", out, sizeof out, "jellyfin.conf", usbConfig.c_str()) == 0);

    writeAll(profileBPath.c_str(), "corrupt");
    assert(pleazyng_profile_credentials_set_active_profile(profileB) == 0);
    std::strcpy(out, "not-cleared");
    assert(read("plex", out, sizeof out) == -1 && out[0] == '\0');

    assert(pleazyng_profile_credentials_set_active_profile(profileA) == 0);
    std::strcpy(out, "not-cleared");
    assert(read("plex", out, 4) == -1 && out[0] == '\0');
    assert(pleazyng_profile_credentials_purge_profile("invalid") == -1);
    assert(pleazyng_profile_credentials_set_active_profile(nullptr) == -1);
    assert(read("plex", out, sizeof out) == -1);
    return 0;
}
