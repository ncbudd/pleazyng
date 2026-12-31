// SPDX-License-Identifier: GPL-3.0-or-later
#include "evo_subtitle.h"
#include "evo_ntfs.h"
#include "evo_boot_log.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

// Use the real player parser, charset converter, external track and selector.
AVFormatContext *play_fmt;
int evo_ntfs_is_url(const char *url){return 0;}
int evo_ntfs_read_file(const char *url,unsigned char **out,size_t *len,size_t max){return -1;}
void evo_boot_log(const char *fmt,...){}
void toast(const char *title,const char *msg){}
void evo_subsync_cancel(void){}
extern unsigned pleazyng_subtitle_track(void);
extern int pleazyng_edit_cue(int,const ProsperoSubtitleCue*);
extern int pleazyng_restore_cues(const ProsperoSubtitleCue*,int);
extern const ProsperoSubtitleCue *pleazyng_external_cue(int);

static void create(const char *path,int count){
    FILE *file=fopen(path,"wb");
    assert(file);
    for(int i=0;i<count;i++){
        fprintf(file,"%d\n%02d:%02d:%02d,000 --> %02d:%02d:%02d,900\nLine %d\n\n",
                i+1,i/3600,i/60%60,i%60,i/3600,i/60%60,i%60,i+1);
    }
    assert(!fclose(file));
}
int main(int argc,char **argv){
    assert(argc==2);
    const char *path=argv[1];
    create(path,8192);
    assert(prospero_subtitle_load_file_quiet(path)==8192);
    assert(prospero_subtitle_select_primary(-1));
    assert(!strcmp(pleazyng_external_cue(8191)->text,"Line 8192"));
    unsigned before=pleazyng_subtitle_track();
    ProsperoSubtitleCue edited={.start_seconds=1,.end_seconds=2,.text="Edited"};
    assert(pleazyng_edit_cue(1,&edited));
    assert(!pleazyng_edit_cue(-1,&edited));
    assert(!pleazyng_edit_cue(8192,&edited));
    assert(!strcmp(prospero_subtitle_active_cue(1.2)->text,"Edited"));
    create(path,8193);
    assert(!prospero_subtitle_load_file_quiet(path));
    create(path,0);
    assert(!prospero_subtitle_load_file_quiet(path));
    create(path,3);
    assert(!truncate(path,(8u<<20)+1));
    assert(!prospero_subtitle_load_file_quiet(path));
    assert(!pleazyng_restore_cues(&edited,8193));
    assert(pleazyng_subtitle_track()==before);
    assert(!strcmp(pleazyng_external_cue(1)->text,"Edited"));
    assert(!strcmp(pleazyng_external_cue(8191)->text,"Line 8192"));
    assert(pleazyng_restore_cues(&edited,1));
    assert(pleazyng_subtitle_track()!=before && !pleazyng_external_cue(1));
    assert(!strcmp(pleazyng_external_cue(0)->text,"Edited"));
    unlink(path);
}
