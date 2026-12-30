// SPDX-License-Identifier: GPL-2.0-only
// Linux scheduler and controller stand-ins for the pinned ICC driver.
// The real icc_query, icc_xfer, icc_send and checksum functions are
// extracted into query_driver.h by emulate.py. No device access.
#include <assert.h>
#include <errno.h>
#include <stdbool.h>
#include <stdint.h>
#include <string.h>
typedef uint8_t u8;
typedef uint16_t u16;
typedef uint32_t u32;
static struct {
    u16 icc_send_xtn_id,reply_length;
    bool reply_ready,late,polled;
    int lock,reply_lock;
    u8 icc_base[4096],icc_doorbell_base[64],reply[2032];
} host,*icc_dev=&host;
static void writeb(u8 value,u8 *p){*p=value;}
static void writew(u16 value,u8 *p){memcpy(p,&value,sizeof(value));}
static void writel(u32 value,u8 *p){memcpy(p,&value,sizeof(value));}
static void mutex_lock(int *m){assert(!*m);*m=1;}
static void mutex_unlock(int *m){assert(*m);*m=0;}
#define mutex_trylock(m) (mutex_lock(m),true)
#define spin_lock_irqsave(m,f) do {mutex_lock(m);(f)=0;}while(0)
#define spin_unlock_irqrestore(m,f) do {assert(!(f));mutex_unlock(m);}while(0)
#define READ_ONCE(v) (v)
#define irqs_disabled() false
#define dev_err(...) ((void)0)
#define dev_warn(...) ((void)0)
#define msecs_to_jiffies(n) (n)
#define mdelay(n) assert(false)
#define icc_poll_reply(n) (assert(false),0UL)
static unsigned long icc_wait_reply(unsigned long remaining);
#include "query_driver.h"

// Feed a reply through the actual transfer function, including its
// checksum consumption. The test controls only the simulated peer.
static unsigned fault;
static void *receiver;
static int (*accept_frame)(void *,const u8 *,unsigned);
static unsigned long icc_wait_reply(unsigned long remaining){
    assert(host.lock && !host.reply_lock && !host.reply_ready);
    assert(host.icc_base[ICC_REG_SOW]==1 && host.icc_doorbell_base[ICC_REG_DOORBELL]==ICC_SEND);
    assert(remaining==ICC_TIMEOUT_MSECS);
    if(fault==1)return 0;
    u8 *r=host.reply;
    memset(r,0,sizeof(host.reply));
    r[0]=0x42;r[1]=fault==4?0x11:0x10;r[3]=0x40;r[4]=3;
    r[6]=host.icc_base[6]^(fault==3);r[7]=host.icc_base[7];r[8]=32;
    // A good transport checksum does not imply a valid HDMI program.
    // Let the receiver see the actual mailbox after icc_send has run.
    unsigned size=host.icc_base[8]|((unsigned)host.icc_base[9]<<8);
    assert(size<=sizeof(host.reply) && receiver && accept_frame);
    r[12]=fault==5?7:accept_frame(receiver,host.icc_base,size)?0:1;
    // Use full 16-bit sum, including IDs with nonzero high bytes.
    unsigned sum=0;
    for(unsigned i=0;i<32;i++)if(i!=10 && i!=11)sum+=r[i];
    r[10]=(u8)sum;r[11]=(u8)(sum>>8);
    if(fault==2)r[15]^=1;
    host.reply_length=32;
    host.reply_ready=true;
    return remaining;
}
void test_query_reset(void *context,int (*receive)(void *,const u8 *,unsigned)){
    receiver=context;
    accept_frame=receive;
    memset(&host,0,sizeof(host));
    host.icc_send_xtn_id=65534;
}
int test_query(u8 *request,u8 *reply,unsigned error){
    fault=error;
    int rc=icc_query(request,reply);
    assert(!host.lock && !host.reply_lock);
    assert(!memcmp(request,host.icc_base,request[8]));
    return rc;
}
