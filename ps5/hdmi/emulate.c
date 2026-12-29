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
// Host memory only. Capture bytes after the upstream sender has assigned
// its own transaction ID, minimum length, flags and checksum.
static struct {
    u16 icc_send_xtn_id;
    u8 icc_base[4096], icc_doorbell_base[64];
} mailbox = {.icc_send_xtn_id = 0xfffe}, *icc_dev = &mailbox;
static void writeb(u8 value, u8 *ptr) { *ptr = value; }
static void writew(u16 value, u8 *ptr) { memcpy(ptr, &value, sizeof(value)); }
static void writel(u32 value, u8 *ptr) { memcpy(ptr, &value, sizeof(value)); }
#include "ps5-icc.h"  // extracted from the pinned kernel by emulate.py

static bool frl_edid_valid, hdr_enabled, bt2020_enabled, muted;
static unsigned int generation = 1, calls, clears;
static u8 hdmi_ic_type, ram[65536];
// Packet copied when the converter sees the VSIF resend pulse.
static u8 latched[31];
static bool sending, record_pair, record_mute;
static void capture_wire(const u8 *data)
{
    u8 request[ICC_MSG_MAX_SIZE] = {};
    unsigned n = data[8] | data[9] << 8;
    assert(n <= sizeof(request));
    memcpy(request, data, n);
    memset(mailbox.icc_base, 0xff, sizeof(mailbox.icc_base));
    memset(mailbox.icc_doorbell_base, 0, sizeof(mailbox.icc_doorbell_base));
    assert(!icc_send(request));
    assert(!mailbox.icc_base[ICC_REG_SOR] && mailbox.icc_base[ICC_REG_SOW] == 1);
    assert(mailbox.icc_doorbell_base[ICC_REG_DOORBELL] == ICC_SEND);
    n = mailbox.icc_base[8] | mailbox.icc_base[9] << 8;
    assert(n >= 32 && n < ICC_MSG_MAX_SIZE && mailbox.icc_base[n] == 0xff);
    printf("wire ");
    for (unsigned k = 0; k < n; ++k) printf("%02x", mailbox.icc_base[k]);
    puts("");
}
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
static unsigned int allm_updates;
static bool allm_record(unsigned int gen, bool on, bool valid)
{
	assert(!on && !valid);
	return gen == generation && frl_edid_valid;
}
static void ps5_hdmi_allm_queue_update(void) { ++allm_updates; }
struct work_struct { int unused; };
#define DECLARE_WORK(name, fn) void (*name)(struct work_struct *) = fn
#include "ps5-dv-link.h"

// Parse the final bytes, independent of the driver's C command structs.
// Only model the documented HDMI packet slot, latch and status bits.
static int icc_query(u8 *in, u8 *out)
{
	if (record_mute) {
		capture_wire(in);
		memset(out, 0, 32);
		out[1] = 0x10;
		out[3] = 0x40;
		out[8] = 32;
		return 0;
	}
	const bool verde = hdmi_ic_type == HDMI_IC_TYPE_VERDE;
	assert(in == out && (muted || plus_claimed) && frl_setup_lock && !i2c_lock);
	assert(in[1] == 0x10 && !in[2] && !in[3]);
	unsigned pulses = 0;
	unsigned end = in[8] | in[9] << 8, n = 16;
	assert(end >= n && end <= ICC_MSG_MAX_SIZE);
	if (record_pair) {
		capture_wire(in);
		printf("icc ");
		for (unsigned k = 0; k < end; ++k) printf("%02x", in[k]);
		puts("");
	}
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
					assert((ram[0x7203] & 0x85) == (plus_claimed ? 1 : 0) && !(ram[0x7214] & 0x10));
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
						assert((ram[0x7203] & 0x81) == (plus_claimed ? 1 : 0));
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
	assert(n == end && pulses == (verde ? 0u : plus_claimed ? 1u : 2u));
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
	record_pair = true;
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
		/* Verify the latch as-is, without repairing the checksum. */
		u8 sum = 0;
		for (unsigned i = 0; i < sizeof(vendor); ++i) sum += vendor[i];
		assert(!sum);
	} else {
		assert(ram[0x3001] == 0x9a && ram[0x3006] == 0x20);
		memcpy(avi + 1, ram + 0x3058, sizeof(avi) - 1);
		memcpy(vendor + 1, ram + 0x30e0, sizeof(vendor) - 1);
	}
	if (dv_sink_modes & PS5_DV_HDMI14B)
		printf("legacy %u ", vic);
	else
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
	record_pair = false;
}

static void test_plus(void)
{
	u8 edid[256] = {0,255,255,255,255,255,255,0,[126]=1,[128]=2,3,18,0,
		0xe5,1,0x8b,0x84,0x90,1,0xe3,5,0x80,0,0xe3,6,4,1};
	u8 data[27] = {0x8b,0x84,0x90,0x40,[26]=0x40};

	for (int i=0;i<127;i++) { edid[127]-=edid[i]; edid[255]-=edid[128+i]; }
	assert(ps5_plus_edid(edid, sizeof(edid)) == 1);
	assert(ps5_plus_edid(edid, sizeof(edid)-1) < 0);
	edid[137]++; edid[255]--;
	assert(ps5_plus_edid(edid, sizeof(edid)) < 0);
	edid[137]--; edid[255]++;
	edid[144] -= 4; edid[255] += 4;
	assert(ps5_plus_edid(edid, sizeof(edid)) < 0);
	edid[144] += 4; edid[255] -= 4;
	hdmi_ic_type = HDMI_IC_TYPE_FLAVA3;
	connect_tv();
	assert(!ps5_hdmi_plus_allowed(data, sizeof(data), generation));
	plus_version = ps5_plus_edid(edid, sizeof(edid));
	assert(!ps5_hdmi_plus_allowed(data, 26, generation));
	assert(!ps5_hdmi_plus_allowed(data, 27, generation-1));
	data[7] = 101;
	assert(!ps5_hdmi_plus_allowed(data, 27, generation));
	data[7] = 0;
	for (int i=0; i<27; i++) {
		data[i] ^= 1;
		assert(ps5_hdmi_plus_allowed(data, 27, generation) == (i >= 4 && i < 14));
		data[i] ^= 1;
	}
	hdmi_ic_type = HDMI_IC_TYPE_VERDE;
	assert(ps5_hdmi_plus_update(data, 27, 1, generation) < 0);
	hdmi_ic_type = HDMI_IC_TYPE_FLAVA3;
	hdr_enabled = false;
	assert(ps5_hdmi_plus_update(data, 27, 1, generation) < 0);
	for (int version=0; version<=1; ++version) {
		connect_tv();
		muted = false;
		edid[255] += edid[137] - version;
		edid[137] = version;
		plus_version = ps5_plus_edid(edid, sizeof(edid));
		assert(plus_version == version);
		unsigned before = calls, restored = allm_updates;
		for (unsigned i=0; i<24; ++i) {
			unsigned id = 1 + version * 24 + i;
			assert(fread(data, 1, 27, stdin) == 27);
			assert(!ps5_hdmi_plus_update(data, 27, id, generation));
			dv_revoke(NULL);
			assert(ps5_hdmi_plus_active(id) == id && !ps5_hdmi_dv_claimed());
			assert(ps5_hdmi_dv_prepare(97, generation) < 0);
			assert(sending && !muted && ram[0x7203] == 0x65 && ram[0x7214] == 1);
			assert(hdr_enabled && bt2020_enabled && !memcmp(latched+4,data,27));
			printf("plus %u ", id);
			for (unsigned j=0;j<sizeof(latched);++j) printf("%02x", latched[j]);
			puts("");
		}
		assert(!ps5_hdmi_plus_update(NULL, 0, 0, 0));
		assert(!sending && !ps5_hdmi_plus_active(0) && ram[0x7203] == 0x61);
		assert(calls == before + 25 && allm_updates == restored + 1);
		assert(!muted && hdr_enabled && bt2020_enabled);
	}
	faults = 1;
	assert(ps5_hdmi_plus_update(data, 27, 1, generation) < 0);
	assert(!sending && !ps5_hdmi_plus_active(0) && hdr_enabled);
	assert(!ps5_hdmi_plus_active(1) && ps5_hdmi_plus_active(2) == ~0U);
	faults = 2;
	assert(ps5_hdmi_plus_update(data, 27, 2, generation) < 0);
	assert(ps5_hdmi_plus_active(0) == ~0U && !ps5_hdmi_dv_stop());
	assert(!ps5_hdmi_plus_active(0));
	unplug_on_write = true;
	assert(ps5_hdmi_plus_update(data, 27, 3, generation) < 0);
	assert(!sending && !ps5_hdmi_plus_active(0) && ps5_hdmi_plus_active(3) == ~0U);
	connect_tv();
	assert(!ps5_hdmi_plus_update(data, 27, 4, generation));
	unplug();
	assert(ps5_hdmi_plus_active(0) == ~0U);
	dv_revoke(NULL);
	assert(!sending && !ps5_hdmi_plus_active(0));
}

int main(void)
{
	record_mute = true;
	for (int quiet = 1; quiet >= 0; --quiet) {
		i2c_init(4);
		i2c_write(0x705f, quiet << 7);
		assert(!i2c_exec());
	}
	record_mute = false;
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
	assert(ps5_dv_packets(4,97,true,false) == -ENODEV);
	/* Retain the real SVD list. Replace the Dolby block and recompute
	 * the CTA checksum for all supported early receiver revisions.
	 */
	edid[145] = 64;
	const u8 sizes[] = {11, 14, 25};
	for (unsigned i = 0; i < sizeof(sizes); ++i) {
		u8 len = sizes[i];
		edid[130] = 19 + len;
		edid[146] = 0xe0 + len;
		edid[151] = (len == 25 ? 0 : 32);
		edid[154] = 0;
		edid[255] = 0;
		for (int i = 128; i < 255; ++i) edid[255] -= edid[i];
		unsigned low = ps5_dv_modes(edid, sizeof(edid));
		assert(low == (PS5_DV_HDMI14B | 0xe0));
		edid[151] |= 2;
		edid[255] -= 2;
		dv_sink_modes = ps5_dv_modes(edid, sizeof(edid));
		assert(dv_sink_modes == (PS5_DV_HDMI14B | 0x3e0));
	}
	connect_tv();
	hdmi_ic_type = HDMI_IC_TYPE_VERDE;
	unsigned before = calls;
	assert(ps5_hdmi_dv_prepare(97, generation) == -ENODEV && calls == before);
	hdmi_ic_type = HDMI_IC_TYPE_FLAVA3;
	assert(!ps5_hdmi_dv_allowed(16, generation));
	for (int v = 93; v <= 97; ++v) run(v);
	unplug_on_write = true;
	connect_tv();
	assert(ps5_hdmi_dv_prepare(93, generation) < 0 && !ps5_hdmi_dv_claimed());
	dv_sink_modes = 1023;
	test_plus();
	assert(!frl_state_lock && !frl_setup_lock && !i2c_lock);
}
