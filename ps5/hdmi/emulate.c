// SPDX-License-Identifier: GPL-2.0-only
// Test the real driver via a host ICC endpoint. No device is opened.
#include <assert.h>
#include <errno.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
typedef uint8_t u8;
typedef uint16_t u16;
typedef uint32_t u32;
#define __packed __attribute__((packed))
#define EXPORT_SYMBOL_GPL(name)
#define DEFINE_MUTEX(name) int name
static int frl_state_lock, frl_setup_lock;
static void mutex_lock(int *m) { assert(!*m); *m = 1; }
static void mutex_unlock(int *m) { assert(*m); *m = 0; }
static void unlock(int **m) { mutex_unlock(*m); }
#define guard(type) int *held __attribute__((cleanup(unlock))) = lock
static int *lock(int *m) { mutex_lock(m); return m; }
#define lockdep_assert_held(m) assert(*(m))
static int icc_query(u8 *in, u8 *out);
#include "ps5-icc.h"  // extracted from the pinned kernel by emulate.py

static bool frl_edid_valid, hdr_enabled, bt2020_enabled, muted;
static unsigned int generation = 1, calls, clears;
static u8 hdmi_ic_type, ram[65536];
// Packet copied when the converter sees the VSIF resend pulse.
static u8 latched[31];
static bool sending;
static bool unplug_on_write, unplug_on_show, fail_show, fail_mute;
static unsigned int faults;
static unsigned int frl_get_sink_generation(void) { return generation; }
#define frl_sink_generation generation_of_link
static u32 generation_of_link;
static void unplug(void) { frl_edid_valid = false; generation_of_link = ++generation; }
static bool ps5_hdmi_sink_present(void) { return frl_edid_valid; }
static void allm_reset(void) { clears++; }
static int ps5_set_video_mute(int on, bool strict)
{
	assert(strict);
	if ((on && fail_mute) || (!on && fail_show)) return -EIO;
	if (!on && unplug_on_show) unplug();
	muted = on;
	return 0;
}
struct work_struct { int unused; };
#define DECLARE_WORK(name, fn) void (*name)(struct work_struct *) = fn
#include "ps5-dv-link.h"

// Parse the final bytes, independent of the driver's C command structs.
// Only model the documented HDMI packet slot, latch and status bits.
static int icc_query(u8 *in, u8 *out)
{
	const bool verde = hdmi_ic_type == HDMI_IC_TYPE_VERDE;
	assert(in == out && muted && frl_setup_lock && !i2c_lock);
	assert(in[1] == 0x10 && !in[2] && !in[3]);
	unsigned pulses = 0;
	unsigned end = in[8] | in[9] << 8, n = 16;
	assert(end >= n && end <= ICC_MSG_MAX_SIZE);
	assert(in[12] == (verde ? 2 : 1) && end == 12u + (in[13] | in[14] << 8));
	for (unsigned i = 0; i < in[15]; i++) {
		assert(n + 4 <= end);
		unsigned op = (in[n] << 8) | in[n+2], stop = n + in[n+1], count = in[n+3];
		n += 4;
		assert(count && stop > n && stop <= end);
		while (count--) {
			assert(n + 3 <= stop);
			unsigned len = in[n], reg = in[n+1] << 8 | in[n+2];
			n += 3;
			assert(reg + len <= sizeof(ram));
			if (op == 0x202) {
				assert(len && n + len <= stop);
				assert(verde ? ((reg == 0x3058 && len == 18) || (reg == 0x30e0 && len == 30)) :
					((reg == 0x7225 && len == 4) || (reg == 0x72c0 && len == 31) ||
					 (reg == 0x7204 && len == 1)));
				if (reg == 0x72c0)
					assert(!(ram[0x7203] & 0x85) && !(ram[0x7214] & 0x10));
				if (reg == 0x7204)
					assert(!ram[reg]);
				memcpy(ram + reg, in + n, len);
				n += len;
			} else if (op == 0x203) {
				assert(len == 1 && n + 2 <= stop);
				assert(verde ? reg == 0x3001 || reg == 0x3006 :
					reg == 0x7203 || reg == 0x7226 || reg == 0x7214);
				u8 value = in[n++], mask = in[n++];
				ram[reg] = (ram[reg] & ~mask) | (value & mask);
			} else if (op == 0x303) {
				assert(!verde && reg == 0x7204 && !len && n < stop);
				u8 pulse = in[n++];
				assert(ram[reg] == pulse && pulse == (pulses ? 0x40 : 0x04));
				if (pulse == 0x04) {
					sending = (ram[0x7203] & 0x04) != 0;
					if (sending) {
						assert(!(ram[0x7203] & 0x81));
						memcpy(latched, ram + 0x72c0, sizeof(latched));
					}
				}
				pulses++;
				ram[reg] = 0;
			} else {
				assert(verde && op == 0x201 && reg == 0x300a && len == 1 && n < stop);
				assert(in[n++] == 1);
			}
		}
		assert(n == stop);
	}
	assert(n == end && pulses == (verde ? 0u : 2u));
	calls++;
	if (unplug_on_write) { unplug_on_write = false; unplug(); }
	memset(out, 0, 14);
	out[1] = 0x10; out[3] = 0x40; out[8] = 14;
	if (faults) { --faults; out[12] = 1; }
	return 0;
}

static void connect_tv(void)
{
	muted = frl_edid_valid = hdr_enabled = bt2020_enabled = true;
	generation_of_link = ++generation;
	memset(ram, 0, sizeof(ram));
	// Start from a conflicting HDR and ALLM policy.
	ram[0x7203] = 0xe1;
	ram[0x7214] = 0x11;
	memset(ram + 0x72c0, 0xa5, 32);
	sending = false;
	memset(latched, 0, sizeof(latched));
	ram[0x3001] = 0x5a;
	ram[0x3006] = 0xa0;
}

static void checksum(u8 *p, size_t size)
{
	u8 sum = 0;
	for (size_t i = 0; i < size; ++i) sum += p[i];
	p[3] = -sum;
}

static void run(u8 vic)
{
	u8 avi[17] = {0x82, 2, 13}, vendor[31] = {0x81};
	connect_tv();
	unsigned old_calls = calls, old_clears = clears;
	assert(!ps5_hdmi_dv_prepare(vic, generation));
	assert(muted && !hdr_enabled && !bt2020_enabled && clears == old_clears + 1);
	assert(ps5_hdmi_dv_claimed() && !ps5_hdmi_dv_active(generation));
	assert(ps5_hdmi_dv_prepare(vic, generation) < 0 && calls == old_calls + 1);
	assert(!ps5_hdmi_dv_show(generation) && ps5_hdmi_dv_active(generation) && !muted);
	dv_revoke(NULL);
	assert(!muted && ps5_hdmi_dv_active(generation));
	if (hdmi_ic_type == HDMI_IC_TYPE_FLAVA3) {
		assert(sending && ram[0x7203] == 0x64 && !ram[0x7204] && ram[0x7214] == 1);
		assert(ram[0x72df] == 0xa5); // exact 31-byte write
		memcpy(avi + 5, ram + 0x7225, 4);
		checksum(avi, sizeof(avi)); // AVI only
		memcpy(vendor, latched, sizeof(vendor));
		assert(vendor[3] == 0x4b); // never synthesize or repair the vendor checksum
	} else {
		assert(ram[0x3001] == 0x9a && ram[0x3006] == 0x20);
		memcpy(avi + 1, ram + 0x3058, sizeof(avi) - 1);
		memcpy(vendor + 1, ram + 0x30e0, sizeof(vendor) - 1);
	}
	printf("%u %u ", hdmi_ic_type, vic);
	for (unsigned i = 0; i < sizeof(avi); ++i) printf("%02x", avi[i]);
	printf(" ");
	for (unsigned i = 0; i < sizeof(vendor); ++i) printf("%02x", vendor[i]);
	puts("");
	unplug();
	assert(!ps5_hdmi_dv_active(generation-1));
	dv_revoke(NULL);
	assert(muted && !ps5_hdmi_dv_claimed());
	if (hdmi_ic_type == HDMI_IC_TYPE_VERDE)
		assert((ram[0x3001] & 0x30) == 0x20);
	else
		assert(!sending && ram[0x7203] == 0x60 && !(ram[0x7226] & 0x0c));
	assert(!ps5_hdmi_dv_stop() && calls == old_calls + 2);
}

int main(void)
{
	u8 edid[256] = {0,255,255,255,255,255,255,0,[126]=1,[128]=2,3,30,0,
		0x4a,144,31,32,33,34,93,94,95,96,97,0xe2,0,64,
		0xeb,1,0x46,0xd0,0,0x48,2,0xb7,0x7f,0x68,0x86,0x85};
	for (int i=0;i<127;i++) { edid[127]-=edid[i]; edid[255]-=edid[128+i]; }
	dv_sink_modes = ps5_dv_modes(edid, sizeof(edid));
	assert(dv_sink_modes == 1023 && !ps5_dv_modes(edid, 255));
	for (size_t i=0; i<sizeof(edid); ++i) {
		edid[i] ^= 1; assert(!ps5_dv_modes(edid, sizeof(edid))); edid[i] ^= 1;
	}
	edid[153] &= ~2; edid[255] += 2;
	assert(!ps5_dv_modes(edid, sizeof(edid)));
	edid[153] |= 2; edid[255] -= 2;
	edid[145] = 0; edid[255] += 64;
	assert(!ps5_dv_modes(edid, sizeof(edid)));
	for (hdmi_ic_type = 2; hdmi_ic_type <= 3; hdmi_ic_type++) {
		for (int v=1; v<=127; v++) if (ps5_dv_bit(v)) run(v);
		connect_tv();
		unsigned prior = calls;
		assert(ps5_hdmi_dv_prepare(98, generation) < 0);
		assert(ps5_hdmi_dv_prepare(97, generation-1) < 0 && calls == prior);
		fail_mute = true;
		assert(ps5_hdmi_dv_prepare(97, generation) == -EIO && !ps5_hdmi_dv_claimed() && calls == prior);
		fail_mute = false;
		unplug_on_write = true;
		assert(ps5_hdmi_dv_prepare(97, generation) < 0 && !ps5_hdmi_dv_claimed());
		connect_tv();
		faults = 2;
		assert(ps5_hdmi_dv_prepare(97, generation) < 0 && ps5_hdmi_dv_claimed());
		assert(ps5_hdmi_dv_show(generation) < 0 && muted);
		assert(!ps5_hdmi_dv_active(generation) && !ps5_hdmi_dv_stop());
		assert(!ps5_hdmi_dv_prepare(97, generation));
		fail_show = true;
		assert(ps5_hdmi_dv_show(generation) < 0 && muted && !ps5_hdmi_dv_claimed());
		fail_show = false;
		assert(!ps5_hdmi_dv_prepare(97, generation));
		unplug_on_show = true;
		assert(ps5_hdmi_dv_show(generation) < 0 && muted && !ps5_hdmi_dv_claimed());
		unplug_on_show = false;
	}
	assert(ps5_dv_packets(4,97,true) == -ENODEV);
	assert(!frl_state_lock && !frl_setup_lock && !i2c_lock);
}
