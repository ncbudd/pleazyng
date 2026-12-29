/* SPDX-License-Identifier: GPL-2.0-only */
/* Standard Dolby Vision capabilities on the actual HDMI port. */
#ifndef PS5_DV_EDID_H
#define PS5_DV_EDID_H

/* Timing bits occupy 0..9. The format flag is valid only with a timing. */
#define PS5_DV_HDMI14B (1U << 10)

static unsigned int ps5_dv_bit(u8 vic)
{
	if (vic == 16)
		return 1;
	if (vic >= 31 && vic <= 34)
		return 1U << (vic - 30);
	if (vic >= 93 && vic <= 97)
		return 1U << (vic - 88);
	return 0;
}

static unsigned int ps5_dv_modes(const u8 *edid, size_t size)
{
	static const u8 magic[] = { 0, 255, 255, 255, 255, 255, 255, 0 };
	unsigned int modes = 0, i, j, pos;
	bool standard = false, vcdb = false, uhd60 = false, legacy = false;

	if (!edid || size < 256 || size != (edid[126] + 1U) * 128 ||
	    memcmp(edid, magic, sizeof(magic)))
		return 0;
	for (i = 0; i < size; i += 128) {
		const u8 *ext = edid + i;
		u8 sum = 0, end = ext[2];

		for (j = 0; j < 128; j++)
			sum += ext[j];
		if (sum)
			return 0;
		if (!i || ext[0] != 2 || ext[1] < 3 || !end)
			continue;
		if (end < 4 || end > 127)
			return 0;
		for (pos = 4; pos < end;) {
			u8 tag = ext[pos] >> 5, len = ext[pos++] & 31;
			const u8 *p = ext + pos;

			pos += len;
			if (pos > end || (tag == 7 && !len))
				return 0;
			if (tag == 2) {
				for (j = 0; j < len; j++) {
					u8 vic = p[j];

					if (vic > 128 && vic <= 192)
						vic -= 128;
					modes |= ps5_dv_bit(vic);
				}
			}
			if (tag != 7)
				continue;
			if (p[0] == 0) {
				if (vcdb || len != 2 || !(p[1] & 64))
					return 0;
				vcdb = true;
			}
			if (p[0] != 1)
				continue;
			if (len < 4)
				return 0;
			if (p[1] != 0x46 || p[2] != 0xd0 || p[3])
				continue;
			if (standard || len < 11)
				return 0;
			if (p[4] >> 5 == 2 && (p[6] & 3) >= 2)
				uhd60 = true;
			else if ((p[4] >> 5 == 1 && (len == 14 || (len == 11 && (p[7] & 3) <= 1))) ||
				 (p[4] >> 5 == 0 && len == 25)) {
				legacy = len != 11 || !(p[7] & 3);
				uhd60 = p[4] & 2;
			} else
				return 0;
			standard = true;
		}
	}
	if (!standard || !vcdb)
		return 0;
	if (!uhd60)
		modes &= ~(ps5_dv_bit(96) | ps5_dv_bit(97));
	if (legacy) {
		modes &= ps5_dv_bit(93) | ps5_dv_bit(94) | ps5_dv_bit(95) |
			 ps5_dv_bit(96) | ps5_dv_bit(97);
		if (modes)
			modes |= PS5_DV_HDMI14B;
	}
	return modes;
}

/* Read the sink's independent HDR10+ VSVDB. Do not require a Dolby
 * block or let a duplicate/malformed block select the application version.
 */
static int ps5_plus_edid(const u8 *edid, size_t size)
{
	static const u8 magic[] = { 0, 255, 255, 255, 255, 255, 255, 0 };
	bool pq = false, rgb = false;
	unsigned int i, j, pos;
	int version = -1;

	if (!edid || size < 256 || size != (edid[126] + 1U) * 128 ||
	    memcmp(edid, magic, sizeof(magic)))
		return -1;
	for (i = 0; i < size; i += 128) {
		const u8 *ext = edid + i;
		u8 sum = 0, end = ext[2];

		for (j = 0; j < 128; j++)
			sum += ext[j];
		if (sum)
			return -1;
		if (!i || ext[0] != 2 || ext[1] < 3 || !end)
			continue;
		if (end < 4 || end > 127)
			return -1;
		for (pos = 4; pos < end;) {
			u8 tag = ext[pos] >> 5, len = ext[pos++] & 31;
			const u8 *p = ext + pos;

			pos += len;
			if (pos > end || (tag == 7 && !len))
				return -1;
			if (tag != 7 || len < 3)
				continue;
			if (p[0] == 5 && (p[1] & 0x80))
				rgb = true;
			if (p[0] == 6 && (p[1] & 4) && (p[2] & 1))
				pq = true;
			if (len >= 4 && p[0] == 1 && p[1] == 0x8b && p[2] == 0x84 && p[3] == 0x90) {
				if (version >= 0 || len < 5 || (p[4] & 3) > 1)
					return -1;
				version = p[4] & 3;
			}
		}
	}
	return pq && rgb ? version : -1;
}

#endif
