// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <pthread.h>
#include <stdbool.h>
#include <stdlib.h>
#include <unistd.h>

// One pool per video chain. The render thread owns it and processes band
// zero. Each job is synchronous so that mpv can immediately recycle its image.
enum { PZ_BANDS = 4 };
typedef void (*pz_job)(void *, int, int);
struct pz_worker {
    struct pz_pool *pool;
    pthread_t thread;
    int index;
};
struct pz_pool {
    pthread_mutex_t mutex;
    pthread_cond_t work, done;
    struct pz_worker worker[PZ_BANDS - 1];
    unsigned serial;
    int count, pending;
    bool quit;
    pz_job job;
    void *context;
};

static void *pz_loop(void *opaque) {
    struct pz_worker *w=opaque;
    struct pz_pool *p=w->pool;
    unsigned seen=0;
    pthread_mutex_lock(&p->mutex);
    for (;;) {
        while (!p->quit && seen==p->serial)
            pthread_cond_wait(&p->work,&p->mutex);
        if (p->quit) break;
        seen=p->serial;
        pthread_mutex_unlock(&p->mutex);
        p->job(p->context,w->index,p->count);
        pthread_mutex_lock(&p->mutex);
        if (!--p->pending) pthread_cond_signal(&p->done);
    }
    pthread_mutex_unlock(&p->mutex);
    return NULL;
}

static struct pz_pool *pz_pool_new(void) {
    struct pz_pool *p=calloc(1,sizeof(*p));
    if (!p) return NULL;
    if (pthread_mutex_init(&p->mutex,NULL)) goto fail;
    if (pthread_cond_init(&p->work,NULL)) goto no_work;
    if (pthread_cond_init(&p->done,NULL)) goto no_done;
    long cores=sysconf(_SC_NPROCESSORS_ONLN);
    p->count=1;
    while (p->count<cores && p->count<PZ_BANDS) {
        struct pz_worker *w=&p->worker[p->count-1];
        w->pool=p;
        w->index=p->count;
        if (pthread_create(&w->thread,NULL,pz_loop,w)) break;
        p->count++;
    }
    return p;
no_done:
    pthread_cond_destroy(&p->work);
no_work:
    pthread_mutex_destroy(&p->mutex);
fail:
    free(p);
    return NULL;
}

static inline void pz_pool_close(struct pz_pool **owner) {
    struct pz_pool *p=*owner;
    if (!p) return;
    pthread_mutex_lock(&p->mutex);
    p->quit=true;
    pthread_cond_broadcast(&p->work);
    pthread_mutex_unlock(&p->mutex);
    for (int i=0;i<p->count-1;i++) pthread_join(p->worker[i].thread,NULL);
    pthread_cond_destroy(&p->done);
    pthread_cond_destroy(&p->work);
    pthread_mutex_destroy(&p->mutex);
    free(p);
    *owner=NULL;
}

static inline int pz_run(struct pz_pool **owner,pz_job job,void *context) {
    if (owner && !*owner) *owner=pz_pool_new();
    struct pz_pool *p=owner?*owner:NULL;
    if (!p || p->count==1) {
        job(context,0,1);
        return 1;
    }
    pthread_mutex_lock(&p->mutex);
    p->job=job;
    p->context=context;
    p->pending=p->count-1;
    ++p->serial;
    pthread_cond_broadcast(&p->work);
    pthread_mutex_unlock(&p->mutex);
    job(context,0,p->count);
    pthread_mutex_lock(&p->mutex);
    while (p->pending) pthread_cond_wait(&p->done,&p->mutex);
    p->context=NULL;
    p->job=NULL;
    pthread_mutex_unlock(&p->mutex);
    return p->count;
}
