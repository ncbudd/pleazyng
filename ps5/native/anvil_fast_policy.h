// SPDX-License-Identifier: GPL-3.0-or-later
#pragma once
#include <stdint.h>

enum {PLZ_ANVIL_FAST_RECOVERY_FRAMES=120};

typedef struct {
    int factor;
    unsigned on_time;
} plz_anvil_fast_policy;

static inline int plz_anvil_fast_factor(const plz_anvil_fast_policy *policy,int base){
    return policy && policy->factor>base?policy->factor:base;
}

// Fast can discard one half of each inference dimension after an overrun,
// with at most two reductions. Source-resolution motion remains unchanged.
static inline void plz_anvil_fast_miss(plz_anvil_fast_policy *policy,int base){
    if(!policy || base<1)return;
    int current=plz_anvil_fast_factor(policy,base);
    if(current<base*4)policy->factor=current*2;
    else policy->factor=current;
    policy->on_time=0;
}

// Restore one resolution step only after five seconds of timely corrections
// at 24 fps. A new miss immediately returns to the lower-cost step.
static inline void plz_anvil_fast_applied(plz_anvil_fast_policy *policy,int base,int64_t elapsed,int64_t budget){
    if(!policy || base<1)return;
    int current=plz_anvil_fast_factor(policy,base);
    if(current<=base){
        policy->factor=base;
        policy->on_time=0;
        return;
    }
    // Do not promote a graph that barely meets its deadline. A resolution
    // increase quadruples the model pixel count.
    if(elapsed>budget-budget/4){
        policy->on_time=0;
        return;
    }
    if(++policy->on_time<PLZ_ANVIL_FAST_RECOVERY_FRAMES)return;
    policy->factor=current/2>base?current/2:base;
    policy->on_time=0;
}
