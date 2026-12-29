/* SPDX-License-Identifier: GPL-2.0-only */
/* Included after the PS5 HDMI driver's TMDS and FRL helpers. */
#include "ps5-dv-edid.h"
#include "ps5-dv-packets.h"

/* frl_state_lock covers EDID publication. frl_setup_lock covers the IC. */
static unsigned int dv_sink_modes;
static bool dv_claimed, dv_prepared, dv_live;
static u32 dv_generation;
static int plus_version = -1;
static bool plus_claimed;
static u32 plus_generation, plus_id, plus_rollback;

bool ps5_hdmi_plus_allowed(const u8 *data, size_t size, u32 generation)
{
	guard(mutex)(&frl_state_lock);
	return hdmi_ic_type == HDMI_IC_TYPE_FLAVA3 && frl_edid_valid &&
		frl_sink_generation == generation && ps5_plus_valid(data, size, plus_version);
}
EXPORT_SYMBOL_GPL(ps5_hdmi_plus_allowed);

/* A failed disable must never read back as a successful switch to HDR10. */
u32 ps5_hdmi_plus_active(u32 expected)
{
	guard(mutex)(&frl_setup_lock);
	if (!plus_claimed) {
		/* For a requested blob, zero specifically confirms successful
		 * rollback on the same, live PQ link. Never imply that a
		 * pending commit or a modeset failure was a safe rollback.
		 */
		if (expected && (expected != plus_rollback || !hdr_enabled ||
		    !bt2020_enabled || plus_generation != frl_get_sink_generation() ||
		    !ps5_hdmi_sink_present()))
			return ~0U;
		return 0;
	}
	if (!plus_id || plus_generation != frl_get_sink_generation() ||
	    !ps5_hdmi_sink_present())
		return ~0U;
	return plus_id;
}
EXPORT_SYMBOL_GPL(ps5_hdmi_plus_active);

static int plus_release(bool restore)
{
	int ret;

	lockdep_assert_held(&frl_setup_lock);
	if (!plus_claimed)
		return 0;
	plus_id = 0;
	ret = ps5_plus_packet(NULL);
	if (!ret) {
		plus_claimed = false;
		if (restore && allm_record(plus_generation, false, false))
			ps5_hdmi_allm_queue_update();
	}
	return ret;
}

/* Called on the atomic commit thread, immediately before the plane update.
 * Readback publishes the matching KMS blob ID only after ICC acceptance.
 */
int ps5_hdmi_plus_update(const u8 *data, size_t size, u32 id, u32 generation)
{
	int ret;

	guard(mutex)(&frl_setup_lock);
	plus_rollback = 0;
	if (!data && !size && !id)
		return plus_release(true);
	if (!id || dv_claimed || !hdr_enabled || !bt2020_enabled ||
	    (plus_claimed && plus_generation != generation) ||
	    !ps5_hdmi_plus_allowed(data, size, generation)) {
		plus_release(true);
		return -EINVAL;
	}
	if (!plus_claimed)
		allm_reset();
	plus_claimed = true;
	plus_id = 0;
	plus_generation = generation;
	ret = ps5_plus_packet(data);
	if (ret || !ps5_hdmi_plus_allowed(data, size, generation)) {
		if (!plus_release(true) && ps5_hdmi_plus_allowed(data, size, generation))
			plus_rollback = id;
		return ret ?: -ENODEV;
	}
	plus_id = id;
	return 0;
}
EXPORT_SYMBOL_GPL(ps5_hdmi_plus_update);

/* Snapshot the format and timing from the same validated connection.
 * Release the EDID lock before contacting the transmitter.
 */
static bool dv_sink_accepts(u8 vic, u32 generation, bool *legacy)
{
	guard(mutex)(&frl_state_lock);
	if (!frl_edid_valid || frl_sink_generation != generation ||
	    !(dv_sink_modes & ps5_dv_bit(vic)))
		return false;
	if ((dv_sink_modes & PS5_DV_HDMI14B) && hdmi_ic_type != HDMI_IC_TYPE_FLAVA3)
		return false;
	if (legacy)
		*legacy = dv_sink_modes & PS5_DV_HDMI14B;
	return true;
}

bool ps5_hdmi_dv_allowed(u8 vic, u32 generation)
{
	return dv_sink_accepts(vic, generation, NULL);
}
EXPORT_SYMBOL_GPL(ps5_hdmi_dv_allowed);

bool ps5_hdmi_dv_claimed(void)
{
	guard(mutex)(&frl_setup_lock);
	return dv_claimed;
}
EXPORT_SYMBOL_GPL(ps5_hdmi_dv_claimed);

bool ps5_hdmi_dv_active(u32 generation)
{
	guard(mutex)(&frl_setup_lock);
	return dv_live && generation == dv_generation &&
		ps5_hdmi_sink_present() && generation == frl_get_sink_generation();
}
EXPORT_SYMBOL_GPL(ps5_hdmi_dv_active);

/* A failed command may have partially latched. Keep the slot reserved until
 * a disable succeeds. A subsequent ordinary modeset rebuilds the AVI and
 * chooses the appropriate ALLM/HDR state from scratch.
 */
static int dv_release(void)
{
	int ret;

	lockdep_assert_held(&frl_setup_lock);
	dv_prepared = false;
	dv_live = false;
	if (!dv_claimed)
		return 0;
	ret = ps5_dv_packets(hdmi_ic_type, 0, false, false);
	if (!ret)
		dv_claimed = false;
	return ret;
}

int ps5_hdmi_dv_stop(void)
{
	guard(mutex)(&frl_setup_lock);
	plus_rollback = 0;
	return plus_claimed ? plus_release(false) : dv_release();
}
EXPORT_SYMBOL_GPL(ps5_hdmi_dv_stop);

int ps5_hdmi_dv_prepare(u8 vic, u32 generation)
{
	bool legacy;
	int ret;

	guard(mutex)(&frl_setup_lock);
	if (dv_claimed || plus_claimed || !ps5_hdmi_dv_allowed(vic, generation))
		return -ENODEV;
	ret = ps5_set_video_mute(1, true);
	if (ret || !dv_sink_accepts(vic, generation, &legacy))
		return ret ?: -ENODEV;
	dv_claimed = true;
	dv_generation = generation;
	allm_reset();
	ret = ps5_dv_packets(hdmi_ic_type, vic, true, legacy);
	if (ret || !ps5_hdmi_dv_allowed(vic, generation)) {
		dv_release();
		return ret ?: -ENODEV;
	}
	dv_prepared = true;
	hdr_enabled = false;
	bt2020_enabled = false;
	return 0;
}
EXPORT_SYMBOL_GPL(ps5_hdmi_dv_prepare);

/* The AMD commit tail calls this only after the primary plane has latched. */
int ps5_hdmi_dv_show(u32 generation)
{
	int ret = -ENODEV;

	guard(mutex)(&frl_setup_lock);
	if (!dv_prepared || generation != dv_generation)
		return -ENODEV;
	dv_prepared = false;
	if (generation == frl_get_sink_generation() && ps5_hdmi_sink_present()) {
		ret = ps5_set_video_mute(0, true);
		if (!ret && generation == frl_get_sink_generation()) {
			dv_live = true;
			return 0;
		}
	}
	ps5_set_video_mute(1, true);
	dv_release();
	return ret ?: -ENODEV;
}
EXPORT_SYMBOL_GPL(ps5_hdmi_dv_show);

/* Notifications run on the controller thread. Only make a new ICC call
 * from process context and never revoke a newer connection's setup.
 */
static void dv_revoke_stale_link(struct work_struct *work)
{
	guard(mutex)(&frl_setup_lock);
	(void)work;
	if (plus_claimed && plus_generation != frl_get_sink_generation())
		plus_release(false);
	if (dv_claimed && dv_generation != frl_get_sink_generation()) {
		ps5_set_video_mute(1, true);
		dv_release();
	}
}
static DECLARE_WORK(dv_revoke, dv_revoke_stale_link);
