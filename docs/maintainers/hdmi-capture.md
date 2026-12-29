# Checking HDMI analyzer traces

Use an independent analyzer between the device and the display. Record the
build, playback settings, title and selected track, receiver chain, display
mode and firmware with the instrument export. Keep the original capture.
The checker accepts normalized observations. It cannot authenticate a trace
or certify the display. No test fixture counts as a physical observation.

## Capture format

Export one JSON object per refresh including repeats. Populate these fields
with observed values. A missing observation makes the trace incomplete.

| Field | Meaning |
| --- | --- |
| `ns` | Monotonic analyzer timestamp in nanoseconds |
| `picture` | Source picture index from a visible counter on the test material or independently matched capture. Repeat the index on a held frame. |
| `width`, `height`, `bits` | Active raster and transport bits per component |
| `avi`, `vsif`, `drm` | Effective AVI, HDR vendor and dynamic range and mastering InfoFrames in hex including type, version, length, checksum and payload. Use JSON null for confirmed absence. Exclude BCH bytes, padding and unrelated packets. |

A capture adapter can supply `aviIsland`, `vsifIsland` and `drmIsland`
instead of, or alongside, the decoded packets. Each is null for a verified
absence or an array of 32 unsigned nine-bit words after sync removal and
TERC4 decoding. Bit 0 carries the header. Bits 1–4 and 5–8 carry the two
successive bits of each of the four subpackets. The reader checks BCH
parity for all five blocks, padding, packet checksums and agreement with
any decoded fields. For the supported 1080p and 2160p VICs it also checks
the raster and the nominal or applicable fractional refresh rate.

The optional `aviTerc4`, `vsifTerc4` and `drmTerc4` fields accept 32
triples of 10-bit TMDS symbols in channel 0, 1, 2 order after clock
alignment and descrambling. The first transmitted bit is bit 0.
Exclude guard bands. Each field can stand alone or accompany decoded
observations. All representations of a packet must agree. See the HDMI
[channel mapping](https://github.com/hdl-util/hdmi/blob/master/src/hdmi.sv)
and [packet layout](https://github.com/hdl-util/hdmi/blob/master/src/packet_assembler.sv).

Use `--require-islands` to require BCH checks on every present packet.
The `islandRefreshes` count excludes refreshes containing a hex-only
observation. A held HDR10+ picture must retain the same effective VSIF.
Do not supply player-generated packets as capture data.

For the PS5 one-picture probe, mark exactly one independently matched
refresh with `"reference": true`, integer `pts` in player ticks and
`rgbCrc32` from its unmodified active RGB24 capture. Include the exported
`pleazyng-playback.json` and optionally the raw captured picture. The script
checks the timing, both InfoFrames, live EDID eligibility and RGB checksum.
A matching checksum alone cannot verify all pictures. The PS5 compatibility
output is expected to fail the Standard DV check until VideoOut can drive the
Dolby VSIF with the matching raster.

For any Standard DV implementation, including Windows and Linux, supply
`--rgb frame.rgb` to verify the active RGB24 carrier. The reader recovers
all three copies of each metadata packet and checks their agreement, CRC,
sequence, byte count, block lengths and padding. With a PS5 probe the
packet count and full raster CRC must also match the exported reference.
Without a probe the check covers the internal consistency of the captured
picture. The captured image stays local.

For an uninterrupted Standard DV run, use `--carrier-prefixes prefixes.rgb`.
Export the first 15,360 active RGB24 pixels of each refresh, including holds,
in raster order without headers or padding. Each trace row consumes exactly
46,080 bytes. The reader validates the three packet repetitions and CRCs,
compares held prefixes byte for byte and checks that the four-bit metadata
ID advances modulo 16 exactly when the payload changes. Start a separate
trace after a seek or output reset. When the PS5 probe and matched full
raster are both supplied, the marked prefix must match the raster. This
check covers the metadata area. It cannot detect corruption elsewhere in
the picture without a full raster comparison.

For a PS5 onboard playback run, [compare the continuous capture with
the console measurements](../../ps5/hdmi/vendor-path.md#check-the-full-movie-signal).
Use the same recording for the off/on/off observations and the movie trace.
Only the movie portion goes into the per-refresh files.

## Comparing Standard Dolby Vision metadata with the player

On Windows or Linux set `PLEAZYNG_STANDARD_DV_TRACE=1` before starting
Pleazyng. During a single uninterrupted TV-led session, export the player
property `plezyng-standard-dv-reference` as plain text. Each line holds
the one-byte metadata ID, one byte indicating whether the producer composed
FEL, and the reconstructed metadata payload, all in hexadecimal. The player
keeps up to 14,400 unique acknowledged pictures. Repeated presentations,
failed submissions and pictures still in the queue add no lines.

Align the reference with the first unique picture in the analyzer trace.
The analyzer still needs one prefix per refresh. The comparison checks
the complete payload and ID for every unique picture and exact repeats
for holds. For a known Profile 7 FEL sequence, also use `--require-fel`.
Omit that option for MEL, Profile 8 and mixed content. The composition flag
comes from the engine. Pixel reconstruction quality needs a separate
comparison against a reference decode.

```sh
python3 scripts/check_hdmi_capture.py display.jsonl --mode standard-dv --fps 24 --refresh 60 \
  --carrier-prefixes prefixes.rgb --dv-reference acknowledged.hex --require-islands --require-fel
```

## Replaying the desktop renderer on a host

The native patch checks run the C++ player packer through the capture reader.
For two simulated minutes, select the HDR soak in Native patch stacks or run
the following from the repository root on Linux.

```bash
c++ -std=c++17 -O3 -pthread linux/runner/mpv/standard_dv_{carrier,frame,carrier_test}.cc -o /tmp/dv-capture
python3 -B scripts/test_desktop_hdmi_capture.py /tmp/dv-capture --seconds 120
```

This generates 2,880 synthetic 4K pictures and 7,200 refreshes. The test
verifies the metadata ID, changing payload, producer flags, AVI and vendor
packets, and all 3:2 holds. It needs about 350 MB of temporary storage. Exit
code 3 reports frame packing over 41.67 ms after all integrity checks pass.
The timing excludes decoding, simulated recorder writes and display latency.
The synthetic FEL flags and simulated data islands provide no device evidence.

## Running a trial

Use a fixed-rate clip with changing highlights, continuous picture numbers,
and display matching enabled. Start after the mode switch. Capture at least
two uninterrupted minutes. Repeat after seeking, changing displays and
switching to an SDR title. Check the display's mode readout independently.

```sh
python3 scripts/check_hdmi_capture.py player-led.jsonl --mode low-latency-dv --fps 24 --refresh 24
python3 scripts/check_hdmi_capture.py pq.jsonl --mode hdr10plus --fps 24000/1001 --refresh 60000/1001
python3 scripts/check_hdmi_capture.py tunnel.jsonl --mode standard-dv --fps 24 --refresh 24 \
  --probe pleazyng-playback.json --rgb matched.rgb --carrier-prefixes prefixes.rgb --require-islands
```

For TV-led receivers using the extended HDMI 1.4b packet, use
`--mode standard-dv-hdmi14b` with the actual refresh rate and capture
prefixes. At 2160p24/25/30 the AVI VIC must be zero and HDMI VIC must
be 3/2/1 respectively. At 2160p50/60 expect AVI VIC 96/97 and no HDMI
VIC. The controller and player currently select 2160p24 or 2160p60.
A normal 5-byte HDMI vendor payload is insufficient. Supply the full
24-byte payload without slot padding. The old PS5 `--probe` measurements
describe the modern Dolby OUI and cannot authenticate this format.

Other modes are `hdr10`, `hlg` and `sdr`. Use the actual transport refresh
rate. The HDR10+ check covers changing VSIF metadata with PQ static metadata.
It does not decode HDMI EMP transport. The TV-led DV check covers RGB
tunnelling. For `low-latency-dv`, capture the actual HDMI signal after
the driver unpacks the carrier. Expect the low-latency Dolby VSIF,
limited 12-bit YCbCr 4:2:2, Rec.2020 NCL and no static HDR packet. The
PS5 RGB reference is only applicable to Standard output. Variable refresh, interpolation
and rate switching require separate analysis. The checker rejects picture
skips, timing gaps, cadence drift and incompatible packets. A successful
comparison always reports `hardwareVerified: false` because this software
alone cannot verify the capture's provenance or the display's response.
