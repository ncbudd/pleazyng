// SPDX-License-Identifier: GPL-3.0-or-later
#include "../native/anvil_fast_policy.h"
#include <assert.h>

int main(void){
    plz_anvil_fast_policy policy={0};
    assert(plz_anvil_fast_factor(&policy,16)==16);
    plz_anvil_fast_miss(&policy,16);
    assert(plz_anvil_fast_factor(&policy,16)==32 && policy.on_time==0);
    plz_anvil_fast_miss(&policy,16);
    assert(plz_anvil_fast_factor(&policy,16)==64 && policy.on_time==0);
    plz_anvil_fast_miss(&policy,16);
    assert(plz_anvil_fast_factor(&policy,16)==64 && policy.on_time==0);
    for(int frame=0;frame<PLZ_ANVIL_FAST_RECOVERY_FRAMES-1;frame++)
        plz_anvil_fast_applied(&policy,16,30000,40000);
    assert(plz_anvil_fast_factor(&policy,16)==64 && policy.on_time==PLZ_ANVIL_FAST_RECOVERY_FRAMES-1);
    plz_anvil_fast_applied(&policy,16,30001,40000);
    assert(policy.factor==64 && !policy.on_time);
    for(int frame=0;frame<PLZ_ANVIL_FAST_RECOVERY_FRAMES-1;frame++)
        plz_anvil_fast_applied(&policy,16,28000,40000);
    plz_anvil_fast_applied(&policy,16,30000,40000);
    assert(plz_anvil_fast_factor(&policy,16)==32 && policy.on_time==0);
    for(int frame=0;frame<PLZ_ANVIL_FAST_RECOVERY_FRAMES;frame++)
        plz_anvil_fast_applied(&policy,16,30000,40000);
    assert(plz_anvil_fast_factor(&policy,16)==16 && policy.on_time==0);
    plz_anvil_fast_applied(&policy,16,30000,40000);
    assert(plz_anvil_fast_factor(&policy,16)==16 && policy.on_time==0);

    policy=(plz_anvil_fast_policy){0};
    plz_anvil_fast_miss(&policy,8);
    assert(plz_anvil_fast_factor(&policy,8)==16);
    plz_anvil_fast_miss(&policy,8);
    assert(plz_anvil_fast_factor(&policy,8)==32);
}
