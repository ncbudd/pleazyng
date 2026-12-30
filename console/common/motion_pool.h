// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include "midpoint.h"

#ifdef __cplusplus
#include <atomic>
#include <condition_variable>
#include <mutex>
#ifdef PLZ_POSIX_MOTION
#include <pthread.h>
#else
#include <thread>
#endif

// One owner (the decoder's synchronous presenter). The caller works too.
// Workers never retain a frame past compose(), including rejected scene cuts.
class PlzMotionPool {
    struct Picture {
        const uint8_t *a,*au,*b,*bu;
        uint8_t *out;
        int w,h;
    } frame{};
    std::atomic<int> next{0};
    std::mutex guard;
    std::condition_variable posted,finished;
    unsigned count=0,pending=0,epoch=0;
    int votes=0;
    bool stop=false;
    static constexpr unsigned max_workers=3;
    unsigned helpers=0;
#ifdef PLZ_POSIX_MOTION
    pthread_t threads[max_workers]{};
#else
    std::thread threads[max_workers];
#endif
    int work() {
        int total=0;
        for(;;) {
            int y=next.fetch_add(64,std::memory_order_relaxed);
            if(y>=frame.h)return total;
            int end=y+64<frame.h?y+64:frame.h;
            total+=plz_midpoint_rows(frame.a,frame.au,frame.b,frame.bu,frame.out,frame.w,frame.h,0,y,end);
        }
    }
    void loop() {
        unsigned seen=0;
        std::unique_lock<std::mutex> lock(guard);
        for(;;) {
            posted.wait(lock,[&]{return stop || epoch!=seen;});
            if(stop)return;
            seen=epoch;
            // The presenter can finish a picture before an idle thread wakes.
            // Only join helpers that actually acquired this frame.
            if(!frame.a)continue;
            ++pending;
            lock.unlock();
            int result=work();
            lock.lock();
            votes+=result;
            if(!--pending)finished.notify_one();
        }
    }
public:
    explicit PlzMotionPool(unsigned requested=3) {
        helpers=requested<max_workers?requested:max_workers;
        for(;count<helpers;++count) {
#ifdef PLZ_POSIX_MOTION
            if(pthread_create(&threads[count],nullptr,[](void *p)->void* {
                static_cast<PlzMotionPool*>(p)->loop();
                return nullptr;
            },this))break;
#else
            try { threads[count]=std::thread([this]{loop();}); }
            catch(...) {break;}
#endif
        }
    }
    ~PlzMotionPool() {
        {std::lock_guard<std::mutex> lock(guard);stop=true;}
        posted.notify_all();
        for(unsigned i=0;i<count;++i) {
#ifdef PLZ_POSIX_MOTION
            pthread_join(threads[i],nullptr);
#else
            threads[i].join();
#endif
        }
    }
    int compose(const uint8_t *a,const uint8_t *au,const uint8_t *b,const uint8_t *bu,
                uint8_t *out,int w,int h) {
        if(!helpers || !a || !au || !b || !bu || !out || w<32 || h<32 || w>3840 ||
           h>2160 || ((w|h)&1) || w*h<1920*1080)
            return plz_midpoint_planes(a,au,b,bu,out,w,h,0);
        std::unique_lock<std::mutex> lock(guard);
        frame={a,au,b,bu,out,w,h};
        next.store(0,std::memory_order_relaxed);
        votes=0;
        ++epoch;
        lock.unlock();
        posted.notify_all();
        int local=work();
        lock.lock();
        finished.wait(lock,[this]{return !pending;});
        frame={};
        return local+votes>0;
    }
};
extern "C" {
#else
typedef struct PlzMotionPool PlzMotionPool;
#endif
PlzMotionPool *plzMotionCreate(void);
PlzMotionPool *plzMotionCreateWith(unsigned helpers);
void plzMotionFree(PlzMotionPool *pool);
int plzMotionFrame(PlzMotionPool *pool,const uint8_t *a,const uint8_t *au,
                   const uint8_t *b,const uint8_t *bu,uint8_t *out,int w,int h);
#ifdef __cplusplus
}
#endif
