# Switch 2 hardware HEVC reverse-engineering notes

## Public decoder surface

The public `nn::codec`/`viddec` surface exposes `H264=0`, `Vp9=1`, `Av1=3`,
and `Vp8=4`. The gap at `2` is the H.265/HEVC slot. The high-level
`videoDecoderCreate` work-size table also has no HEVC entry. The public
`libounce` client uses GSV root command `906` (`OpenVideoDecoderCreator`),
creator command `1` (`OpenDecoder`), and decoder commands `201`
(`InitializeVideoDecoder`, carrying `u64 work_size`, `u32 codec`,
`u32 input_format`, `u32 output_format`, `u32 output_mode`), `101`
(`Configure`, carrying codec parameter sets and dimensions), `3` (submission
event), `109` (submit), `311`/`212` (image registration), `6`/`207`/`8`
(start/stop/flush), and `115` (finalize).

The public issue tracker says H.265 is not supported by GSV; the Switch 2 GSV
stack nevertheless contains H.265 decode support in GSV1 and the underlying
Tegra decoder. The `ouncebrew/FFmpeg` port notes describe the implementation
as present but rejected by GSV1 before decode by a codec bitmask. This is
consistent with the missing public enum/work-size entry and with the fact
that a `viddec` slot-2 request is refused. The exact bitmask location cannot
be read from the public update because the GSV1 image is encrypted (see
`FIRMWARE.md`).

There is no caller-reachable service-0x10 type-0 or H.265 codepath in the
public API. `kaiHEN`'s RO patch service restricts process-memory access to
applications and FS; it does not expose the GSV1 process handle, so patching
GSV1's bitmask needs a separate GSV1-root/process privilege primitive. Do not
replace the CPU fallback with an unverified GPU/MMIO path.

## ForSystem decoder root commands

Switchbrew documents a separate GSV root path:

- `904 InitializeVideoDecoderContextForSystem(u32)` — returns a
  `VideoDecoderCreatorSession`.
- `921` / `922` — ForSystem image-pool aliases.

These are distinct from the public `viddec` path (`906`). `switch2_probe.h`
calls `901` (video-decoder access), then `904` with candidate `u32` inputs
(0, 1, 2, 3, 4, `0xffffffff`, the low process program ID, and the low ARUID).
If a call returns a valid creator handle, the probe creates a decoder session
(command `1`), sends command `201` with codec slot `2` and a synthetic 4K30
configuration, then finalizes/closes the session. The result is recorded in
the probe detail as `gsv904[arg]=...,h265=...`.

If any input is accepted and command `201` also succeeds, a physical console
run would show that the ForSystem path bypasses the normal bitmask. Eglantine
stubs command `904` with result `0x1759` and no handle, and its viddec session
calls return `0x58369`; that is an HLE limitation, not a console result.

## Probe matrix

`console/switch2/switch2_probe.h` and the NRO in
`console/switch2/emulation/probe` record:

- firmware display version/platform from `setsysGetFirmwareVersion`;
- VI2 HDR status (`104`) and paper white (`105`), when a VI2 display exists;
- public `viddec` 4K30 trials for H.264, VP9, AV1 and VP8, plus 4K60 AV1;
- raw codec-slot-2 initialization (`hevcRaw codec=2`) with a 320 MiB work
  buffer and the synthetic `ViddecDecoderConfig`;
- GSV `904` ForSystem acquisition and codec-2 command-201 results;
- root `906` with resolution-unlimited, root `905` `u8` 0/1, and root `902`
  creator results plus codec-2 command-201.

The probe writes the complete line to `sdmc:/s2probe.log`. Eglantine's latest
run logged `fw=23.0.0|NX`, `gsv904[...]=5977`, `gsv906unlimited=0,h265=58369`,
`gsv905[0/1]=0,h265=5977`, `gsv902=0,h265=5977`, `h264..vp8 hw4k30=fail
rc=0x58369`, `hevc=no SDK work-size entry`, `4k60=rejected`, and
`hevcRaw codec=2 init=58369 open=58369`. These are reproducible emulator
results for the *paths*, not evidence about GSV1's hardware policy.

## Player service trial and fallback

The normal Switch 2 build requests slot 2 through the public decoder service
for 8-bit 4:2:0 HEVC Main at a known, supported frame rate. The high-level
SDK table has no HEVC work-size entry, so `console/switch2/hevc_service.h`
reserves 320 MiB of work memory, the requested NV12 image pools and a bounded
packet queue, then uses the same SDK submission, sync, copy and shutdown
operations as other codecs. A refusal ends the trial; no firmware changes are
made. The service can still reject every request on a given system. If the public
creator path refuses slot 2, `hevc_service.h` closes it and retries alternate
creator routes in order: GSV root `904` (ForSystem creator) with the probe's
candidate `u32` inputs, root `906` with `resolution_unlimited=true`, root
`905` (`InitializeVideoDecoderContext2`) with `u8` 0 and 1, and root `902`
(`InitializeVideoDecoderContext`). Every returned creator uses the ordinary
decoder session commands (`1`, `201`, `101`, etc.). It keeps the GSV root
reference until both creator and decoder close. The host fixture stubs all
alternate creators as rejected; a console run is needed to know whether any
route is admitted.

FFmpeg converts stream configuration and samples to Annex B. A failed open
keeps the original FFmpeg route. After startup, the player keeps
compressed packets back to the most recent keyframe that reached the
display queue. Only a successful submission advances the timestamp limit
and enters replay history. A refused packet goes to FFmpeg exactly once,
after the retained packets. The player checks that each returned timestamp
matches an accepted packet and that no earlier displayable picture is
missing. Discard-only packets cannot establish a match. When a packet lacks
PTS, its submitted timestamp (DTS or zero) can identify it but cannot
establish presentation order. Seek preroll is excluded from the missing
picture check. Checking before advancing the keyframe preserves the previous
group of pictures for replay. Repeated or backward output timestamps also
trigger recovery. This check makes no fixed frame rate assumption.

During the final drain, delayed pictures share one 300 ms wait budget.
Time spent queuing frames reduces the remaining wait. Once the latest
timestamp arrives, the player polls without waiting. It releases stale
images before copying them. A burst of 24 stale images in one drain
triggers replay, including repeated preroll after a seek.

A refused submission, timeout, failed copy, incomplete drain or 24 packets without
output triggers software replay. Reaching the history limit (256 packets
or 16 MiB of payload) also switches playback to software, even on a
healthy decoder with a long keyframe interval. FFmpeg uses the filtered
parameters and replays in decode order without seeking, skipping pictures
already queued for display. Main10, Dolby Vision and PQ/HLG sources stay on the existing
software path to preserve color precision and metadata.

The emulatable test path is `console/tests/hevc_service.c` (run by
`console/switch2/build.sh` through `console/tests/hevc_service.sh`). It
compiles the generated submission path with a fake service and real FFmpeg
HEVC packets, covering admission, refusal at command `201`, partial image
setup, submit refusal, timeout, copy failure, stalled output and incomplete
drain. The fixture also injects missing pictures at startup, before a
keyframe, after a seek and during drain, plus a repeated timestamp.
It tests output before the first submit, a timestamp between valid pictures,
a flood of stale or repeated preroll frames and delayed output both within
and beyond a simulated wait budget. It checks presentation order across four groups of B-frame video and verifies
that the decoder releases every acquired image. Every software-recovered
picture must match the Y, U and V checksums from an uninterrupted FFmpeg
decode of the original MP4. Set `PLZ_HEVC_UHD=1` to run the same cases at
3840 × 2160 instead of the default 160 × 96. The service is simulated at
both sizes.

The standalone probe reports the raw service result for a synthetic configuration; it cannot
establish that a picture was decoded. For a console run, use the moving SDR
HEVC fixture and check displayed frames with
`hardware.py counters last-playback.json --expect hevcHardware`.

## Firmware and emulation

The public 23.0.1 system update (`Firmware.23.0.1.zip`) contains encrypted
`NHR0` NCAs; no public key set exists for its key generation, and
`beetool`/hactool/Eglantine do not parse `NHR0`. `ns2jb` and `OunceCake` can
dump decrypted system code from a running console, and `nx2_qemu` can boot
such a dump, but no public GSV1 dump was found. Details are in
`FIRMWARE.md`; Eglantine build/run steps and the full player build result
are in `emulation/README.md`.
