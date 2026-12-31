// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
// Wire contract shared with lib/services/companion_remote/remote_auth_service.dart.
// A public server/user identity lets devices find one another. Only the separate
// 128-bit pairing capability authorizes a remote control session.
#include "private_gateway.hpp"
#include <openssl/kdf.h>
#include <memory>
#include <set>
#include <ctime>
#include <limits>

namespace plz {
class CompanionProtocol {
public:
    using Text=std::string;
    using Key=std::array<unsigned char,32>;
    using Json=std::unique_ptr<cJSON,decltype(&cJSON_Delete)>;
    enum class Backend { PlexHome, DirectPlex, MediaBrowser };
    struct Identity {
        Backend backend{};
        Text server,user;
        std::set<Text> members;
    };
    static Text hex(const unsigned char* data,size_t size){
        static constexpr char digits[]="0123456789abcdef";
        Text value;
        for(size_t i=0;i<size;++i){value+=digits[data[i]>>4];value+=digits[data[i]&15];}
        return value;
    }
    static Text randomId(){
        std::array<unsigned char,16> data{};
        if(RAND_bytes(data.data(),data.size())!=1)return {};
        Text result=hex(data.data(),data.size());
        OPENSSL_cleanse(data.data(),data.size());
        return result;
    }
    static Text base64(const unsigned char *data,int count){
        Text encoded(4*((count+2)/3)+1,0);
        int n=EVP_EncodeBlock(reinterpret_cast<unsigned char*>(encoded.data()),data,count);
        if(n<0)return {};
        encoded.resize(n);return encoded;
    }
    static bool validHex(const Text& id){
        return id.size()==32 && id.find_first_not_of("0123456789abcdef")==Text::npos;
    }
    static Json parse(const Text& value){
        // Keep untrusted nesting off the render thread's limited stack.
        int depth=0;bool quote=false,escape=false;
        for(char c:value){
            if(!c)return Json(nullptr,cJSON_Delete);
            if(escape){escape=false;continue;}
            if(quote && c=='\\'){escape=true;continue;}
            if(c=='"')quote=!quote;
            if(quote)continue;
            if(c=='[' || c=='{')++depth;
            if(c==']' || c=='}')--depth;
            if(depth<0 || depth>16)return Json(nullptr,cJSON_Delete);
        }
        return Json(depth || quote?nullptr:cJSON_ParseWithLength(value.data(),value.size()),cJSON_Delete);
    }
private:
    Key discovery{},pair{},hostNonce{},session{};
    Text client,context;
    std::set<Text> allowed;
    Text peerUser;
    uint64_t sent=0,received=0;
    bool paired=false,ready=false;
    static void put(unsigned char* dst,uint64_t n,int len){
        while(len){dst[--len]=static_cast<unsigned char>(n);n>>=8;}
    }
    static Text field(const Text& t){
        unsigned char size[4];put(size,t.size(),4);
        return Text(reinterpret_cast<char*>(size),4)+t;
    }
    static Text bytes(const Key& data){return Text(reinterpret_cast<const char*>(data.data()),data.size());}
    static bool derive(Key& out,const void* data,int length,const Text& salt,const char* label){
        using Handle=std::unique_ptr<EVP_PKEY_CTX,decltype(&EVP_PKEY_CTX_free)>;
        Handle ctx(EVP_PKEY_CTX_new_id(EVP_PKEY_HKDF,nullptr),EVP_PKEY_CTX_free);
        size_t size=out.size();
        return ctx && EVP_PKEY_derive_init(ctx.get())>0 &&
            EVP_PKEY_CTX_set_hkdf_md(ctx.get(),EVP_sha256())>0 &&
            (salt.empty() || EVP_PKEY_CTX_set1_hkdf_salt(ctx.get(),reinterpret_cast<const unsigned char*>(salt.data()),salt.size())>0) &&
            EVP_PKEY_CTX_set1_hkdf_key(ctx.get(),static_cast<const unsigned char*>(data),length)>0 &&
            EVP_PKEY_CTX_add1_hkdf_info(ctx.get(),reinterpret_cast<const unsigned char*>(label),std::strlen(label))>0 &&
            EVP_PKEY_derive(ctx.get(),out.data(),&size)>0 && size==out.size();
    }
    static bool mac(const Key& key,const Text& input,Key& result){
        unsigned size=0;
        return HMAC(EVP_sha256(),key.data(),key.size(),reinterpret_cast<const unsigned char*>(input.data()),
                    input.size(),result.data(),&size) && size==result.size();
    }
public:
    static bool printable(const Text& s){
        if(s.empty() || s.size()>256)return false;
        for(unsigned char c:s)if(c<32 || c==127)return false;
        return true;
    }
    CompanionProtocol()=default;
    CompanionProtocol(const CompanionProtocol&)=delete;
    CompanionProtocol& operator=(const CompanionProtocol&)=delete;
    ~CompanionProtocol(){clear();}
    const Text& authenticatedUser()const{return peerUser;}
    void reset(){
        peerUser.clear();sent=received=0;ready=false;
        OPENSSL_cleanse(session.data(),session.size());
        OPENSSL_cleanse(hostNonce.data(),hostNonce.size());
    }
    void clear(){
        reset();paired=false;allowed.clear();client.clear();context.clear();
        OPENSSL_cleanse(pair.data(),pair.size());
        OPENSSL_cleanse(discovery.data(),discovery.size());
    }
    bool configure(const Identity& source,const Text& capability,const Text& installation){
        clear();
        if(!validHex(capability) || !validHex(installation) || !printable(source.server))return false;
        const char* label;
        Text input;
        if(source.backend==Backend::DirectPlex){
            label="direct-plex-discovery";input=privateLower(source.server);allowed.insert("plex-direct");
        }else{
            if(!printable(source.user))return false;
            input=field(privateLower(source.server))+field(privateLower(source.user));
            if(source.backend==Backend::PlexHome){
                label="home-secret";allowed=source.members;
                if(allowed.empty() || !allowed.count(source.user))return false;
            }else{label="jellyfin-secret";allowed.insert(source.user);}
        }
        Key identity{},tag{};
        if(!derive(identity,input.data(),input.size(),"plezy-remote-v1",label) ||
           !mac(identity,"auth-context-id",tag) ||
           !derive(discovery,identity.data(),identity.size(),"","discovery"))return false;
        context="v1."+privateB64Url(tag.data(),16);
        client="ps5-"+installation;
        unsigned char secret[16];
        auto nibble=[](char c){return c<='9'?c-'0':c-'a'+10;};
        for(int i=0;i<16;i++)secret[i]=(nibble(capability[2*i])<<4)|nibble(capability[2*i+1]);
        paired=derive(pair,secret,16,bytes(identity),"plezy-remote-pairing-v2");
        OPENSSL_cleanse(secret,sizeof secret);
        return paired;
    }
    Text beacon(const Text& ip,int port,std::time_t time)const{
        Key tag{},signature{};
        if(!paired || !mac(discovery,"identify|"+std::to_string(time/300),tag))return {};
        const auto hash=hex(tag.data(),tag.size()),number=std::to_string(port);
        if(!mac(discovery,field("1")+field(hash)+field("Pleazyng PS5")+field("ps5")+
                field(client)+field(number)+field(ip),signature))return {};
        return R"({"app":"plezy","v":1,"homeHash":")"+hash+R"(","name":"Pleazyng PS5","platform":"ps5","clientId":")"+
            client+R"(","port":)"+number+R"(,"ips":[")"+ip+R"("],"hmac":")"+hex(signature.data(),signature.size())+R"("})";
    }
    Text challenge(){
        reset();
        if(!paired || RAND_bytes(hostNonce.data(),hostNonce.size())!=1)return {};
        return R"({"type":"challenge","protocolVersion":2,"nonce":")"+base64(hostNonce.data(),hostNonce.size())+
            R"(","hostClientId":")"+client+R"(","authContexts":[{"id":")"+context+R"(","hostClientId":")"+client+R"("}]})";
    }
    bool authenticate(const Text& value){
        if(!paired || ready || value.size()>8192)return false;
        auto message=parse(value);
        auto get=[&](const char* name){return privateJsonString(message.get(),name);};
        auto version=cJSON_GetObjectItemCaseSensitive(message.get(),"protocolVersion");
        if(!cJSON_IsNumber(version) || version->valuedouble!=2 || get("type")!="auth" ||
           get("authContextId")!=context)return false;
        const auto user=get("userUUID"),device=get("deviceName"),os=get("platform");
        const auto id=get("clientIdentifier"),proof=get("authTag"),nonce=get("clientNonce");
        if(!allowed.count(user) || !printable(device) || !printable(os) || !printable(id) ||
           proof.size()!=64 || nonce.size()!=44 || nonce.back()!='=')return false;
        unsigned char raw[33];
        if(EVP_DecodeBlock(raw,reinterpret_cast<const unsigned char*>(nonce.data()),44)!=33 ||
           base64(raw,32)!=nonce)return false;
        const Text salt=bytes(hostNonce)+Text(reinterpret_cast<const char*>(raw),32);
        Key tag{},secret{};
        if(!mac(pair,"plezy-auth-v1|"+salt+field(client)+field(user)+field(id)+field(device)+field(os),tag) ||
           CRYPTO_memcmp(proof.data(),hex(tag.data(),tag.size()).data(),64)!=0)return false;
        ready=derive(secret,pair.data(),pair.size(),salt,"plezy-session-v1") &&
            derive(session,secret.data(),secret.size(),"","encryption");
        OPENSSL_cleanse(secret.data(),secret.size());
        if(ready)peerUser=user;
        return ready;
    }
    bool packet(bool sending,const Text& input,Text& output){
        output.clear();
        auto& counter=sending?sent:received;
        if(!ready || counter==std::numeric_limits<uint64_t>::max() || input.size()>65535 ||
           (!sending && input.size()<=16))return false;
        unsigned char iv[12];put(iv,sending?1:2,4);put(iv+4,counter,8);
        using Ctx=std::unique_ptr<EVP_CIPHER_CTX,decltype(&EVP_CIPHER_CTX_free)>;
        Ctx ctx(EVP_CIPHER_CTX_new(),EVP_CIPHER_CTX_free);
        int n=0,last=0,size=int(input.size())-(sending?0:16);
        Text buffer(size+16,0);
        auto dst=reinterpret_cast<unsigned char*>(buffer.data());
        if(!ctx || !EVP_CipherInit_ex(ctx.get(),EVP_aes_256_gcm(),nullptr,session.data(),iv,sending?1:0) ||
           !EVP_CipherUpdate(ctx.get(),dst,&n,reinterpret_cast<const unsigned char*>(input.data()),size) ||
           (!sending && !EVP_CIPHER_CTX_ctrl(ctx.get(),EVP_CTRL_GCM_SET_TAG,16,const_cast<char*>(input.data()+size))) ||
           EVP_CipherFinal_ex(ctx.get(),dst+n,&last)!=1 || n+last!=size ||
           (sending && !EVP_CIPHER_CTX_ctrl(ctx.get(),EVP_CTRL_GCM_GET_TAG,16,dst+size)))return false;
        buffer.resize(sending?size+16:size);
        output.swap(buffer);++counter;return true;
    }
};
} // namespace plz
