/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * PS5 HDMI bridge packet RAM, included by drivers/ps5/hdmi.c.
 * FLAVA3 Standard DV slot from Bryan Hoban's PS5 Pro implementation
 * (dangerouslaser/linux-ps5 b67d95f52056), adapted to the muted transaction.
 * ALLM, VERDE and AVI from ps5-linux/ps5-linux-patches 309a293991c1.
 * Caller owns frl_setup_lock, with video muted during the switch.
 */
#ifndef PS5_DV_PACKETS_H
#define PS5_DV_PACKETS_H

static bool ps5_dv_vic(u8 vic)
{
	return vic == 16 || (vic >= 31 && vic <= 34) || (vic >= 93 && vic <= 97);
}

/* No arbitrary register or packet data is accepted from user space. */
static int ps5_dv_packets(unsigned int chip, u8 vic, bool on, bool legacy)
{
	u8 vendor[31] = { 0x81, 1, 27, 0, 0x46, 0xd0, 0, 2 };
	u8 avi[18] = { 2, 13, 0, 0, 0x20, 8, vic };
	u8 sum;
	unsigned int i;

	if (on && !ps5_dv_vic(vic))
		return -EINVAL;

	if (legacy) {
		if (!on || chip != HDMI_IC_TYPE_FLAVA3 || vic < 93 || vic > 97)
			return -EINVAL;
		/* HDMI 1.4b extended VSIF. Replace the entire bank, including
		 * the previous Dolby OUI and the unused three trailing bytes.
		 */
		vendor[2] = 24;
		vendor[4] = 0x03;
		vendor[5] = 0x0c;
		vendor[7] = 0;
		if (vic <= 95) {
			vendor[7] = 0x20;
			vendor[8] = 96 - vic;
			avi[6] = 0;
		}
	}

	if (on) {
		sum = 0;
		for (i = 0; i < sizeof(vendor); i++)
			sum += vendor[i];
		vendor[3] = -sum;
	}

	if (chip == HDMI_IC_TYPE_FLAVA3) {
		i2c_init(1);
		if (on) {
			/* Disarm ALLM, the legacy slot and static DRM before
			 * reusing the shared bank. Undo setAllmFlava3's flag.
			 */
			i2c_mask(0x7203, 0, 0x85);
			i2c_mask(0x7214, 0, 0x10);
			/* The legacy VSIF slot takes HB0..2, PB0 and PB1..27
			 * in one transfer. PB0 is software-generated here.
			 */
			i2c_write_data(0x72c0, vendor, sizeof(vendor));
			i2c_mask(0x7203, 0x04, 0x04);
		} else {
			i2c_mask(0x7203, 0, 0x04);
		}
		i2c_write(0x7204, 0x04);
		i2c_waitclear(0x7204, 0x04);
		if (on)
			/* AVI PB2..5. RGB8 setup supplies PB1 and zero bars. */
			i2c_write_data(0x7225, avi + 4, 4);
		else
			i2c_mask(0x7226, 0, 0x0c);
		i2c_write(0x7204, 0x40);
		i2c_waitclear(0x7204, 0x40);
		return i2c_exec();
	}
	if (chip != HDMI_IC_TYPE_VERDE)
		return -ENODEV;

	/* VERDE omits HB0 in packet RAM but includes it in the checksum. */
	i2c_init(2);
	if (on) {
		sum = 0x82;
		for (i = 0; i < sizeof(avi); i++)
			sum += avi[i];
		avi[2] = -sum;
		i2c_begin_block();
		i2c_write_data(0x3058, avi, sizeof(avi));
		i2c_write_data(0x30e0, vendor + 1, sizeof(vendor) - 1);
		i2c_end_block();
		/* Use the HF-VSIF slot with DRM disabled, preserving audio. */
		i2c_mask(0x3001, 0x90, 0xf0);
		i2c_mask(0x3006, 0x20, 0xb0);
	} else {
		i2c_mask(0x3001, 0x20, 0x30);
	}
	i2c_cmd_2_1(0x300a, 0x01);
	return i2c_exec();
}

/* Generated Profile A only. No application-provided OUI, header,
 * checksum, window coordinates or curve may reach the controller.
 */
static bool ps5_plus_valid(const u8 *data, size_t size, int version)
{
	unsigned int i;

	if (!data || size != 27 || (version != 0 && version != 1) ||
	    data[0] != 0x8b || data[1] != 0x84 || data[2] != 0x90 ||
	    data[3] != version * 64 || (version && data[7] > 100) || data[26] != 0x40)
		return false;
	for (i = 14; i < 26; i++)
		if (data[i])
			return false;
	return true;
}

/* Use FLAVA3's legacy slot. Keep the static PQ DRM packet and the AVI
 * colorimetry running for the entire sequence, including rollback.
 */
static int ps5_plus_packet(const u8 *payload)
{
	u8 vendor[31] = { 0x81, 1, 27 };
	unsigned int i;
	u8 sum = 0;

	i2c_init(1);
	if (payload) {
		memcpy(vendor + 4, payload, 27);
		for (i = 0; i < sizeof(vendor); i++)
			sum += vendor[i];
		vendor[3] = -sum;
		i2c_mask(0x7203, 0, 0x84);
		i2c_mask(0x7214, 0, 0x10);
		i2c_write_data(0x72c0, vendor, sizeof(vendor));
		i2c_mask(0x7203, 0x04, 0x04);
	} else {
		i2c_mask(0x7203, 0, 0x04);
	}
	i2c_write(0x7204, 0x04);
	i2c_waitclear(0x7204, 0x04);
	return i2c_exec();
}

#endif
