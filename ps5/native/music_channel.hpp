// SPDX-License-Identifier: GPL-3.0-or-later
// Included inside Hub. Mirrors MusicWirePayload and the receiver half of
// MusicConnectChannel. Only the authenticated companion transport calls it.
    struct MusicChannel {
        static constexpr size_t chunk=16384,limit=256*chunk;
        string incoming,request,reply,body;
        int next=0,count=0;
        size_t sent=0;
        HomeClock::time_point expires{};
        static bool fields(cJSON *o,std::initializer_list<const char*> keys){
            if(!cJSON_IsObject(o))return false;
            std::set<string> seen;
            for(auto p=o->child;p;p=p->next){
                if(!p->string || !seen.insert(p->string).second ||
                   std::find(keys.begin(),keys.end(),string(p->string))==keys.end())return false;
            }
            return true;
        }
        void discard(){
            incoming.clear();request.clear();next=count=0;
        }
        // Keep a single, bounded response. Pull a fragment only after the
        // socket has drained enough to accept its complete encrypted packet.
        void answer(const string& id,string data){
            if(id.empty() || !reply.empty())return;
            if(data.empty() || data.size()>limit)data=R"({"ok":false})";
            reply=id;body=std::move(data);sent=0;
        }
        string pull(){
            if(reply.empty())return {};
            const size_t n=std::min(chunk,body.size()-sent);
            auto data=CompanionProtocol::base64(reinterpret_cast<const unsigned char*>(body.data()+sent),int(n));
            string frame=R"({"t":47,"d":{"v":1,"id":")"+reply+R"(","reply":true,"i":)"+
                std::to_string(sent/chunk)+R"(,"n":)"+std::to_string((body.size()+chunk-1)/chunk)+
                R"(,"data":")"+data+R"("}})";
            sent+=n;
            if(sent==body.size()){reply.clear();body.clear();}
            return frame;
        }
        bool receive(const string& frame,string& id,string& data,HomeClock::time_point now){
            if(!reply.empty())return false;
            if(now>=expires)discard();
            auto message=CompanionProtocol::parse(frame);
            auto d=prop(message.get(),"d");
            if(frame.find("\\u0000")!=string::npos || !fields(d,{"v","id","reply","i","n","data"}) || Party::number(d,"v")!=1 ||
               !cJSON_IsFalse(prop(d,"reply")))return false;
            auto token=str(d,"id");
            if(!CompanionProtocol::validHex(token))return false;
            int i=int(Party::number(d,"i",255)),n=int(Party::number(d,"n",256));
            if(request.empty() && !i && n>0){
                request=token;count=n;expires=now+std::chrono::seconds(15);
            }
            if(request!=token)return false;
            auto encoded=str(d,"data");
            if(i!=next || n!=count || encoded.empty() || encoded.size()>4*((chunk+2)/3) || encoded.size()%4){
                discard();return false;
            }
            string raw(3*(encoded.size()/4),0);
            int len=EVP_DecodeBlock(reinterpret_cast<unsigned char*>(raw.data()),
                reinterpret_cast<const unsigned char*>(encoded.data()),int(encoded.size()));
            len-=(encoded.back()=='=')+(encoded[encoded.size()-2]=='=');
            if(len<=0 || len>int(chunk) || (i+1<n && len!=int(chunk)) ||
               CompanionProtocol::base64(reinterpret_cast<const unsigned char*>(raw.data()),len)!=encoded){
                discard();return false;
            }
            incoming.append(raw,0,len);
            if(++next!=count)return false;
            id=request;data=std::move(incoming);discard();return true;
        }
    } channel;
