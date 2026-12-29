/* SPDX-License-Identifier: GPL-2.0-only */
/*
 * PS5 HDMI bridge packet RAM, included by drivers/ps5/hdmi.c.
 * Register sequencing from ps5-linux/ps5-linux-patches 309a293991c1,
 * setAllmFlava3(), setAllmVerde(), verde_packets() and the AVI writers.
 * Caller owns frl_setup_lock, with video muted during the switch.
 */
#ifndef PS5_DV_PACKETS_H
#define PS5_DV_PACKETS_H

static bool ps5_dv_vic(u8 vic)
{
	return vic == 16 || (vic >= 31 && vic <= 34) || (vic >= 93 && vic <= 97);
}

/* No arbitrary register or packet data is accepted from user space. */
static int ps5_dv_packets(unsigned int chip, u8 vic, bool on)
{
	u8 vendor[30] = { 1, 27, 0, 0x46, 0xd0, 0, 2 };
	u8 avi[18] = { 2, 13, 0, 0, 0x20, 8, vic };
	u8 sum;
	unsigned int i;

	if (on && !ps5_dv_vic(vic))
		return -EINVAL;

	if (chip == HDMI_IC_TYPE_FLAVA3) {
		u8 header[] = { 0x81, 1, 27 };
		u8 payload[28] = { 0x46, 0xd0, 0, 2 };

		i2c_init(1);
		/* Stop HF-VSIF before replacing its RAM. */
		i2c_mask(0x7203, 0, 0x80);
		if (on) {
			/* Disable static DRM. The IC supplies both PB0 checksums. */
			i2c_mask(0x7203, 0, 0x05);
			i2c_mask(0x7206, 0x80, 0x80);
			i2c_mask(0x7214, 0x10, 0x10);
			i2c_begin_block();
			/* AVI PB2..5. The RGB8 modeset supplies PB1 and zero bars. */
			i2c_write_data(0x7225, avi + 4, 4);
			i2c_write_data(0x72c0, header, sizeof(header));
			i2c_write_data(0x72c4, payload, sizeof(payload));
			i2c_end_block();
			i2c_write(0x7204, 0x40);
			i2c_waitclear(0x7204, 0x40);
			i2c_mask(0x7203, 0x80, 0x80);
			i2c_mask(0x7204, 0x80, 0x80);
			i2c_waitclear(0x7204, 0x80);
		}
		return i2c_exec();
	}
	if (chip != HDMI_IC_TYPE_VERDE)
		return -ENODEV;

	/* VERDE omits HB0 in packet RAM but includes it in the checksum. */
	i2c_init(2);
	if (on) {
		sum = 0x81;
		for (i = 0; i < sizeof(vendor); i++)
			sum += vendor[i];
		vendor[2] = -sum;
		sum = 0x82;
		for (i = 0; i < sizeof(avi); i++)
			sum += avi[i];
		avi[2] = -sum;
		i2c_begin_block();
		i2c_write_data(0x3058, avi, sizeof(avi));
		i2c_write_data(0x30e0, vendor, sizeof(vendor));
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

#endif
