// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif
// UI thread. A request holds the normal pause, including audio, throughout.
int plz_frame_request(int direction,uint64_t now);
int plz_frame_poll(uint64_t now);
void plz_frame_cancel(void);
int plz_frame_busy(void);
// Demux thread. Tickets > 1 distinguish a preview from ordinary seek flags.
int plz_frame_ready(int ticket,int success);
#ifdef __cplusplus
}
#endif

#ifdef PLZ_FRAME_IMPLEMENTATION
#include <pthread.h>
#include <limits.h>
extern double resume_base_offset_seconds;

enum { STEP_IDLE,STEP_PARK,STEP_SEEK,STEP_DECODE,STEP_REPLAY,STEP_DONE,STEP_ERROR };
static pthread_mutex_t step_lock=PTHREAD_MUTEX_INITIALIZER;
static struct {
    int state,ticket,reverse;
    int64_t origin,previous,target;
    uint64_t deadline;
} step;

static void step_state(int state){__atomic_store_n(&step.state,state,__ATOMIC_RELEASE);}
static int step_state_now(void){return __atomic_load_n(&step.state,__ATOMIC_ACQUIRE);}
static int step_decode(void){return step_state_now()==STEP_DECODE;}
int plz_frame_busy(void){return step_state_now()!=STEP_IDLE;}

void plz_frame_cancel(void){
    pthread_mutex_lock(&step_lock);
    step_state(STEP_IDLE);
    pthread_mutex_unlock(&step_lock);
}
int plz_frame_request(int direction,uint64_t now){
    int ok=0;
    pthread_mutex_lock(&step_lock);
    if(!plz_frame_busy() && g_pp_pb.active && !g_pp_pb.seek_discarding &&
       (direction==1 || direction==-1)){
        step.reverse=direction<0;
        step.previous=-1;step.origin=-1;
        step.deadline=now+15000;
        step_state(STEP_PARK);
        ok=1;
    }
    pthread_mutex_unlock(&step_lock);
    return ok;
}
static void step_seek(int64_t us){
    step.ticket=step.ticket<2 || step.ticket==INT_MAX?2:step.ticket+1;
    step.target=us;
    step_state(STEP_SEEK);
    // Demux truncates the seconds -> microseconds conversion. Stay inside
    // the same microsecond even on a binary floating-point round trip.
    if(!prospero_request_inplace_seek(((double)us+.25)/1000000.,step.ticket))step_state(STEP_ERROR);
}
int plz_frame_ready(int ticket,int success){
    pthread_mutex_lock(&step_lock);
    int current=step_state_now()==STEP_SEEK && ticket==step.ticket;
    if(current)step_state(success?STEP_DECODE:STEP_ERROR);
    pthread_mutex_unlock(&step_lock);
    return current;
}

// The decoder is parked while the UI takes its anchor or requests a
// second seek. The existing demux path owns flushing and decoder reset.
int plz_frame_poll(uint64_t now){
    int result=0;
    if(!plz_frame_busy())return 0;
    pthread_mutex_lock(&step_lock);
    int state=step_state_now();
    if(state==STEP_DONE){step_state(STEP_IDLE);result=1;}
    else if(state==STEP_ERROR || now>=step.deadline || !g_pp_pb.active){
        if(step.origin>=0 && g_pp_pb.active){
            resume_base_offset_seconds=(double)step.origin/1000000.;
            g_pp_pb.seek_discarding=0;
        }
        step_state(STEP_IDLE);result=-1;
    }else if(state==STEP_PARK && player_paused && video_decode_parked){
        int64_t current=g_pp_pb.display_pts_us;
        if(!g_pp_pb.gl_ready || !g_pp_pb.hold_valid || current<0 || current>31536000000000LL ||
           (step.reverse && !current))step_state(STEP_ERROR);
        else{
            step.origin=current;
            // Seek backwards from just before the displayed PTS. Decode the
            // actual predecessor, including across GOPs and variable rates.
            step_seek(current+(step.reverse?-1:1));
        }
    }else if(state==STEP_REPLAY && video_decode_parked){
        step.reverse=0;
        step_seek(step.previous);
    }
    pthread_mutex_unlock(&step_lock);
    return result;
}

static void step_eof(void){
    pthread_mutex_lock(&step_lock);
    if(step_decode())step_state(step.reverse && step.previous>=0?STEP_REPLAY:STEP_ERROR);
    pthread_mutex_unlock(&step_lock);
}

// Called only from the video thread. The reverse scan never publishes
// scratch planes. Its second pass lands on the observed predecessor.
static void step_present(const pp_frame *frame){
    pthread_mutex_lock(&step_lock);
    if(step_decode()){
        const int64_t pts=frame->pts_us;
        if(pts<0 || pts>31536000000000LL){
            if(pts==INT64_MIN || pts>31536000000000LL)step_state(STEP_ERROR);
        }else if(step.reverse){
            if(pts<step.origin){
                if(pts>step.previous)step.previous=pts;
            }else step_state(step.previous<0?STEP_ERROR:STEP_REPLAY);
        }else if(pts>=step.target){
            if((step.previous>=0 && pts!=step.previous) ||
               pp_playback_push_frame(&g_pp_pb,frame)!=0)step_state(STEP_ERROR);
            else{
                pp_playback_pause(&g_pp_pb);
                double seconds=(double)pts/1000000.;
                first_video_pts_seconds=video_clock_seconds=seconds;
                resume_base_offset_seconds=seconds;
                audio_seek_discard_until=seconds;
                step_state(STEP_DONE);
            }
        }
    }
    pthread_mutex_unlock(&step_lock);
}
#endif
