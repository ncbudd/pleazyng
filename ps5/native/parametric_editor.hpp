// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "equalizer.h"
#include <algorithm>
#include <cstdio>
#include <string>

namespace plztv {
// All edits are local until a successful save. Fixed-size rows keep the
// current band and the Save action visible even with 32 filters.
struct ParametricEditor {
    enum Field { Enable, Gain, Band, Type, Frequency, Level, Q, Add, Remove, Restore, Save, Count };
    PlzParametric current{},draft{};
    int index=0,step=1;
    void open(){draft=current;index=0;step=1;}
    static std::string decimal(int value,int scale){
        char text[32];
        std::snprintf(text,sizeof text,scale==10?"%.1f":"%.2f",double(value)/scale);
        return text;
    }
    void labels(std::string *rows)const{
        static const char *types[]={"Peak","Low shelf","High shelf"};
        rows[Enable]=draft.enabled?"Enabled    On":"Enabled    Off";
        rows[Gain]="Output gain    "+decimal(draft.db10,10)+" dB";
        if(draft.count){
            const auto& b=draft.bands[index];
            rows[Band]="Band    "+std::to_string(index+1)+" of "+std::to_string(draft.count);
            rows[Type]=std::string("Filter    ")+types[b.type];
            rows[Frequency]="Frequency    "+std::to_string(b.hz)+" Hz";
            rows[Level]="Gain    "+decimal(b.db10,10)+" dB";
            rows[Q]="Q    "+decimal(b.q100,100);
        }else{
            rows[Band]="No bands";rows[Type]="Filter";rows[Frequency]="Frequency";
            rows[Level]="Gain";rows[Q]="Q";
        }
        rows[Add]="Add band";rows[Remove]="Remove band";
        rows[Restore]="Discard changes";rows[Save]="Save for this profile";
    }
    std::string help(int field)const{
        if(field==Frequency || field==Q || field==Level || field==Gain){
            const int unit=field==Frequency?1:field==Q?100:10;
            std::string increment=unit==1?std::to_string(step)+" Hz":decimal(step,unit)+(unit==10?" dB":"");
            return "Step "+increment+"    Cross to change step";
        }
        return "Left / Right to adjust     Save to apply";
    }
    template<class Engine> std::string edit(Engine& e,const std::string& owner,int field,bool select,bool reset,int sign){
        if(field==Enable)draft.enabled=reset?0:!draft.enabled;
        else if(field==Save && select){
            if(owner!=e.profile() || !e.saveCorrection(owner,draft))return "Could not save. Check the active profile.";
            current=draft;e.applyCorrection(current);return "Parametric equalizer saved";
        }else if(field==Restore && select){open();return "Changes discarded";}
        else if(field==Add && select){
            if(draft.count==PLZ_PARAM_MAX)return "Maximum of 32 bands";
            index=draft.count++;draft.bands[index]={0,1000,0,100};
        }else if(field==Remove && select && draft.count){
            for(int i=index+1;i<draft.count;i++)draft.bands[i-1]=draft.bands[i];
            draft.bands[--draft.count]={};
            index=std::max(0,std::min(index,draft.count-1));
        }else if(field==Gain || field==Level || field==Frequency || field==Q){
            if(field!=Gain && !draft.count)return "Add a band first";
            if(select){step=step>=1000?1:step*10;return {};}
            int delta=sign*step;
            if(field==Gain)draft.db10=reset?0:std::clamp(draft.db10+delta,-240,240);
            else{
                auto& b=draft.bands[index];
                if(field==Frequency)b.hz=reset?1000:std::clamp(b.hz+delta,10,22000);
                if(field==Level)b.db10=reset?0:std::clamp(b.db10+delta,-240,240);
                if(field==Q)b.q100=reset?100:std::clamp(b.q100+delta,10,2000);
            }
        }else if(field==Band && draft.count)index=reset?0:(index+sign+draft.count)%draft.count;
        else if(field==Type && draft.count){
            auto& t=draft.bands[index].type;t=reset?0:(t+sign+3)%3;
        }
        return {};
    }
};
}
