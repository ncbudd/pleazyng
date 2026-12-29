// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once

#include <algorithm>
#include <array>
#include <cctype>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <iterator>
#include <string>
#include <openssl/crypto.h>
#include <openssl/evp.h>
#include <openssl/rand.h>
#include <openssl/sha.h>

namespace plz::parental {
struct Rating {
    const char *token;
    int age;
};

inline constexpr Rating ratings[]={
    {"tvy",0},{"tvy7",7},{"tvg",0},{"tvpg",7},{"tv14",13},{"tvma",18},
    {"g",0},{"u",0},{"all",0},{"allages",0},{"general",0},{"kids",0},
    {"e",0},{"ec",0},{"pg",7},{"pg13",13},{"12",12},{"12a",12},
    {"13",13},{"14",14},{"15",15},{"m",15},{"ma15",16},{"r",16},
    {"16",16},{"fsk12",12},{"fsk16",16},{"fsk18",18},{"vm14",14},
    {"vm16",16},{"vm18",18},{"18",18},{"nc17",18},{"x",18},{"r18",18},
    {"ao",18},{"adult",18},{"mature",18}
};

inline std::string compact(const std::string& value){
    std::string result;
    result.reserve(value.size());
    for(unsigned char c:value)if(std::isalnum(c))result.push_back(char(std::tolower(c)));
    return result;
}

inline bool unrated(const std::string& value){
    static constexpr const char *tokens[]={"nr","unrated","notrated","none","unknown",
        "notapplicable","na","notavailable"};
    return std::find_if(std::begin(tokens),std::end(tokens),[&](const char *token){
        return value==token;
    })!=std::end(tokens);
}

inline int rank(const std::string& value){
    const auto key=compact(value);
    if(key.empty() || unrated(key))return -1;
    for(const auto& candidate:ratings)if(key==candidate.token)return candidate.age;
    if(key.rfind("rated",0)==0 && key.size()>5)return rank(key.substr(5));
    size_t best=0;
    int age=-1;
    for(const auto& candidate:ratings){
        const size_t length=std::strlen(candidate.token);
        if(length>1 && length>best && key.rfind(candidate.token,0)==0){
            best=length;age=candidate.age;
        }
    }
    if(age>=0)return age;
    for(size_t i=0;i<key.size();++i)if(std::isdigit(static_cast<unsigned char>(key[i]))){
        int number=key[i]-'0';
        if(i+1<key.size() && std::isdigit(static_cast<unsigned char>(key[i+1])))
            number=number*10+key[i+1]-'0';
        if(number<=18)return number;
        break;
    }
    if(key.find("mature")!=std::string::npos || key.find("adult")!=std::string::npos ||
       key.find("explicit")!=std::string::npos)return 18;
    if(key.find("teen")!=std::string::npos)return 13;
    if(key.find("child")!=std::string::npos || key.find("kid")!=std::string::npos)return 0;
    return -1;
}

inline bool allowed(const std::string& value,int limit,bool blockUnrated){
    const int age=rank(value);
    return age<0?!blockUnrated:age<=limit;
}

inline bool decodeBase64(const std::string& text,unsigned char *out,size_t expected){
    // EVP_DecodeBlock emits complete triples, including padding bytes.
    // Only copy the validated, unpadded bytes to the caller's fixed buffer.
    if(!expected || expected>96 || text.size()!=4*((expected+2)/3))return false;
    unsigned char decoded[96]{};
    const int count=EVP_DecodeBlock(decoded,reinterpret_cast<const unsigned char*>(text.data()),
                                    int(text.size()));
    if(count!=int(text.size()/4*3))return false;
    unsigned char encoded[129]{};
    const int n=EVP_EncodeBlock(encoded,decoded,int(expected));
    const bool valid=n==int(text.size()) && std::memcmp(encoded,text.data(),text.size())==0;
    if(valid)std::memcpy(out,decoded,expected);
    OPENSSL_cleanse(decoded,sizeof(decoded));
    return valid;
}

inline std::string encodeBase64(const unsigned char *data,size_t size){
    std::string out(4*((size+2)/3),'\0');
    const int n=EVP_EncodeBlock(reinterpret_cast<unsigned char*>(out.data()),data,int(size));
    if(n<0)return {};
    out.resize(size_t(n));
    return out;
}

inline std::string hashWithSalt(const std::string& pin,const std::array<unsigned char,16>& salt){
    if(pin.size()!=4 || !std::all_of(pin.begin(),pin.end(),[](unsigned char c){return c>='0' && c<='9';}))
        return {};
    std::array<unsigned char,32> key{};
    if(PKCS5_PBKDF2_HMAC(pin.data(),int(pin.size()),salt.data(),int(salt.size()),210000,
                         EVP_sha256(),int(key.size()),key.data())!=1)return {};
    auto result="pbkdf2-sha256:210000:"+encodeBase64(salt.data(),salt.size())+":"+
                encodeBase64(key.data(),key.size());
    OPENSSL_cleanse(key.data(),key.size());
    return result;
}

inline std::string hashPin(const std::string& pin){
    std::array<unsigned char,16> salt{};
    if(RAND_bytes(salt.data(),int(salt.size()))!=1)return {};
    return hashWithSalt(pin,salt);
}

inline bool legacyPinHash(const std::string& value){
    return value.size()==64 && std::all_of(value.begin(),value.end(),[](unsigned char c){
        return (c>='0' && c<='9') || (c>='a' && c<='f');
    });
}

inline bool verifyPin(const std::string& pin,const std::string& encoded){
    if(pin.size()!=4 || !std::all_of(pin.begin(),pin.end(),[](unsigned char c){return c>='0' && c<='9';}) ||
       encoded.empty() || encoded.size()>256)return false;
    if(legacyPinHash(encoded)){
        const std::string input="plezy-app-profile-pin-v1:"+pin;
        std::array<unsigned char,SHA256_DIGEST_LENGTH> digest{};
        SHA256(reinterpret_cast<const unsigned char*>(input.data()),input.size(),digest.data());
        char hex[SHA256_DIGEST_LENGTH*2+1]{};
        for(size_t i=0;i<digest.size();++i)std::snprintf(hex+i*2,3,"%02x",digest[i]);
        const bool matches=CRYPTO_memcmp(hex,encoded.data(),encoded.size())==0;
        OPENSSL_cleanse(digest.data(),digest.size());
        OPENSSL_cleanse(hex,sizeof(hex));
        return matches;
    }
    constexpr const char prefix[]="pbkdf2-sha256:210000:";
    if(encoded.compare(0,sizeof(prefix)-1,prefix)!=0)return false;
    const auto separator=encoded.find(':',sizeof(prefix)-1);
    if(separator==std::string::npos || encoded.find(':',separator+1)!=std::string::npos)return false;
    std::array<unsigned char,16> salt{};
    std::array<unsigned char,32> expected{},actual{};
    if(!decodeBase64(encoded.substr(sizeof(prefix)-1,separator-(sizeof(prefix)-1)),salt.data(),salt.size()) ||
       !decodeBase64(encoded.substr(separator+1),expected.data(),expected.size()))return false;
    if(PKCS5_PBKDF2_HMAC(pin.data(),int(pin.size()),salt.data(),int(salt.size()),210000,
                         EVP_sha256(),int(actual.size()),actual.data())!=1)return false;
    const bool matches=CRYPTO_memcmp(actual.data(),expected.data(),actual.size())==0;
    OPENSSL_cleanse(actual.data(),actual.size());
    OPENSSL_cleanse(expected.data(),expected.size());
    return matches;
}
} // namespace plz::parental
