// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "dialogue.hpp"
#include <vector>
#include <memory>
#include <cstdint>

namespace plztv {
struct SubtitleReview {
    using Text=std::string;
    using Cues=std::vector<DialogueCue>;
    enum Row { Line, Edit, Start, End, Undo, Redo, Save, Version, Load, Export, Delete, Upload, Count };
    enum ServerRow { Language, Forced, Hearing, Send, ServerCount };
    struct Receipt { Text message; };
    std::shared_ptr<Receipt> receipt;
    Text destination,language,description;
    bool sending=false,forced=false,hearing=false;
    int size()const{return sending?int(ServerCount):int(Count)-int(destination.empty());}
    static Text date(const Text& name){
        Text formatted=name.substr(0,19);
        if(formatted.size()==19)formatted[13]=formatted[16]=':';
        return formatted+" UTC";
    }
    struct Change {int index;DialogueCue before,after;};
    std::vector<Change> changes;
    std::vector<Text> versions;
    int index=0,version=0,position=0,confirm=-1;
    unsigned track=0;
    bool typing=false;
    DialogueCue original;
    static bool valid(const DialogueCue& c){
        if(!c.valid() || c.text.size()>511 || c.text.front()=='\n' || c.text.back()=='\n' ||
           c.text.find("\n\n")!=Text::npos || c.text.find_first_not_of(" \n")==Text::npos)return false;
        // Reject truncated input and overlong UTF-8 before changing live text.
        for(size_t i=0;i<c.text.size();){
            unsigned v=static_cast<unsigned char>(c.text[i++]);
            if(v=='\n')continue;
            if(v<32 || v==127)return false;
            if(v<128)continue;
            int n=v>=194 && v<=223?1:v>=224 && v<=239?2:v>=240 && v<=244?3:0;
            if(!n || i+n>c.text.size())return false;
            v&=(1u<<(6-n))-1;
            for(int j=0;j<n;j++){
                unsigned b=static_cast<unsigned char>(c.text[i++]);
                if((b&192)!=128)return false;
                v=(v<<6)|(b&63);
            }
            if((n==2 && v<2048) || (n==3 && v<65536) || (v>=0xd800 && v<=0xdfff) || v>0x10ffff)return false;
        }
        return true;
    }
    // The revision store accepts only our exact serialized SRT. Read the
    // complete snapshot before replacing the active track.
    static bool parse(const Text& s,Cues& result){
        if(s.empty() || s.size()>(8u<<20))return false;
        Cues cues;size_t pos=0;
        while(pos<s.size()){
            auto number=std::to_string(cues.size()+1)+"\n";
            if(cues.size()>=8192 || s.compare(pos,number.size(),number))return false;
            pos+=number.size();
            auto end=s.find('\n',pos);
            if(end==Text::npos || end-pos>34)return false;
            auto timing=s.substr(pos,end-pos);
            int a,b,c,d,e,f,g,h;
            if(std::sscanf(timing.c_str(),"%4d:%2d:%2d,%3d --> %4d:%2d:%2d,%3d",&a,&b,&c,&d,&e,&f,&g,&h)!=8)return false;
            double start=a*3600+b*60+c+d/1000.,stop=e*3600+f*60+g+h/1000.;
            pos=end+1;end=s.find("\n\n",pos);
            if(end==Text::npos || end-pos>511)return false;
            DialogueCue cue{start,stop,s.substr(pos,end-pos)};
            if(!valid(cue) || (!cues.empty() && start<cues.back().start) ||
               timing!=Dialogue::stamp(start)+" --> "+Dialogue::stamp(stop))return false;
            cues.push_back(std::move(cue));pos=end+2;
        }
        result=std::move(cues);return true;
    }
    static bool identical(const DialogueCue& a,const DialogueCue& b){
        return a.start==b.start && a.end==b.end && a.text==b.text;
    }
    template<class E> void open(E& e){
        if(track!=e.track()){
            auto active=receipt;
            *this={};track=e.track();receipt=active;
        }
        sending=false;
        destination=e.uploadScope();
        Dialogue d;d.nearest(e);index=d.index;
        versions=e.revisions();version=0;confirm=-1;typing=false;
    }
    template<class E> Text update(E& e,Text *rows,Text& preview){
        if(track!=e.track()){open(e);return "Subtitle track changed";}
        Text message;
        if(receipt && !receipt->message.empty()){
            message=receipt->message;
            receipt.reset();
        }
        if(typing && !e.keyboard()){
            typing=false;
            auto text=e.submittedText();
            if(sending && !text.empty()){
                auto code=e.languageCode(text);
                if(!code.empty())language=code;
                else message="Enter a language name or ISO code";
            }else if(!text.empty()){
                auto cue=original;cue.text=std::move(text);
                message=change(e,original,cue);
            }
        }
        if(sending){
            rows[Language]="Language    "+(language.empty()?Text("Choose"):language);
            rows[Forced]=Text("Forced    ")+(forced?"On":"Off");
            rows[Hearing]=Text("Hearing impaired    ")+(hearing?"On":"Off");
            rows[Send]=receipt?"Uploading…":confirm==Send?"Confirm server upload":"Upload to "+e.serverName();
            preview=description;
            return message;
        }
        auto cue=e.cue(index);
        preview=cue.valid()?cue.text:"Choose an external track or restore a saved version";
        std::replace(preview.begin(),preview.end(),'\n',' ');
        rows[Line]=cue.valid()?"Line "+std::to_string(index+1)+" of "+std::to_string(e.cues()):"No line selected";
        rows[Edit]="Edit text";
        rows[Start]="Start";rows[End]="End";
        if(cue.valid()){
            rows[Start]+="    "+Dialogue::stamp(Dialogue::time(cue.start,e.scale(),e.subtitle()));
            rows[End]+="    "+Dialogue::stamp(Dialogue::time(cue.end,e.scale(),e.subtitle()));
        }
        rows[Undo]="Undo    "+std::to_string(position);
        rows[Redo]="Redo    "+std::to_string(changes.size()-position);
        rows[Save]="Save new version";
        rows[Version]=versions.empty()?"No saved versions":"Version "+std::to_string(version+1)+"    "+date(versions[version]);
        rows[Load]=confirm==Load?"Confirm replacement of current track":"Restore version";
        rows[Export]="Export current SRT to USB";
        rows[Upload]=receipt?"Uploading…":"Attach saved version to server";
        rows[Delete]=confirm==Delete?"Confirm deletion of saved version":"Delete version";
        return message;
    }
    template<class E> Text change(E& e,const DialogueCue& before,const DialogueCue& after){
        if(!valid(after) || after.end-after.start<.001)return "Check text and timing";
        if(track!=e.track() || !e.external() || !identical(e.cue(index),before))return "Line changed. Reopen review.";
        if(identical(before,after))return "No changes";
        if((index && e.cue(index-1).start>after.start) ||
           (index+1<e.cues() && after.start>e.cue(index+1).start))return "Keep lines in time order";
        if(!e.changeLine(index,after))return "Line could not be updated";
        changes.resize(position);
        if(changes.size()==100)changes.erase(changes.begin());
        changes.push_back({index,before,after});position=int(changes.size());
        return "Preview updated. Save to keep edits.";
    }
    template<class E> Text input(E& e,int row,bool select,bool reset,int sign){
        int previous=confirm;confirm=-1;
        if(track!=e.track()){open(e);return "Subtitle track changed";}
        if(typing)return {};
        if(sending){
            if(receipt)return "Upload in progress";
            if(row==Language && select){typing=true;e.editLanguage(language);}
            if(row==Forced)forced=reset?false:!forced;
            if(row==Hearing)hearing=reset?false:!hearing;
            if(row!=Send || !select)return {};
            if(language.empty())return "Choose the subtitle language first";
            if(previous!=Send){confirm=Send;return "Press Cross again to upload this version";}
            if(destination.empty() || destination!=e.uploadScope())return "Server changed. Reopen the editor.";
            auto raw=e.readVersion(versions[version]);
            Cues check;
            if(!parse(raw,check))return "Saved version unavailable";
            auto result=std::make_shared<Receipt>();
            if(!e.upload(destination,raw,language,forced,hearing,result))return "Could not start upload. Local copy kept.";
            receipt=result;return "Uploading…";
        }
        if(row==Upload && select){
            if(receipt)return "Upload in progress";
            if(versions.empty())return "Save a version first";
            if(destination.empty() || destination!=e.uploadScope())return "Server changed. Reopen the editor.";
            Cues check;
            if(!parse(e.readVersion(versions[version]),check))return "Saved version unavailable";
            description="Version "+std::to_string(version+1)+" · "+date(versions[version])+" · "+
                std::to_string(check.size())+" lines · "+check.front().text;
            std::replace(description.begin(),description.end(),'\n',' ');
            language=e.languageCode({});forced=hearing=false;sending=true;return {};
        }
        if(row==Version || row==Load || row==Delete){
            if(versions.empty())return "No saved versions";
            if(row==Version){version=reset?0:std::clamp(version+sign,0,int(versions.size())-1);return {};}
            if(!select)return {};
            if(previous!=row){confirm=row;return "Press Cross again to confirm";}
            if(row==Delete){
                if(receipt)return "Wait for the upload to finish";
                if(!e.deleteVersion(versions[version]))return "Could not remove version";
                versions=e.revisions();version=0;return "Deleted saved version";
            }
            Cues cues;
            if(!parse(e.readVersion(versions[version]),cues) || !e.attach(cues))return "Could not restore this version";
            open(e);return "Version restored for playback";
        }
        if(!e.external())return "Choose an external subtitle file";
        if(row==Line){index=reset?0:std::clamp(index+sign,0,std::max(0,e.cues()-1));return {};}
        if(row==Export && select)return Dialogue{}.exportSrt(e);
        if(row==Save && select){
            Text srt;
            auto reason=Dialogue{}.serialize(e,srt);
            if(!reason.empty())return reason;
            Cues check;
            if(!parse(srt,check) || check.size()!=size_t(e.cues()))return "Check text or timing before saving";
            if(!e.writeVersion(srt))return "Could not save. Check storage and version limit.";
            versions=e.revisions();version=0;return "Version saved";
        }
        if((row==Undo || row==Redo) && select){
            int i=position-(row==Undo);
            if(i<0 || i>=int(changes.size()))return "No more changes";
            const auto& change=changes[i];
            if(!identical(e.cue(change.index),row==Undo?change.after:change.before) ||
               !e.changeLine(change.index,row==Undo?change.before:change.after))return "Line changed. Reopen review.";
            index=change.index;position+=row==Undo?-1:1;
            return row==Undo?"Edit undone":"Edit restored";
        }
        auto c=e.cue(index);
        if(!c.valid())return "No line selected";
        if(row==Edit && select){
            original=c;typing=true;e.editText(c.text);return {};
        }
        if((row==Start || row==End) && !reset && !select){
            auto next=c;
            (row==Start?next.start:next.end)+=sign*.1*e.scale();
            return change(e,c,next);
        }
        return {};
    }
};
}
