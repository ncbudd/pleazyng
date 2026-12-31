# Switch 2 hardware HEVC reverse-engineering notes

The public `nn::codec`/`viddec` surface exposes `H264=0`, `Vp9=1`, `Av1=3`,
and `Vp8=4`. The gap at `2` is the H.265/HEVC slot. The Switch 2 GSV stack
contains H.265 decode support in GSV1 and the underlying Tegra decoder, but
GSV1 rejects H.265 before the decode path uses a codec bitmask. This is
consistent across the public libounce service definitions, the Ounce2NX HLE
codec surface, and the `ouncebrew/FFmpeg` GSV port notes.

There is no caller-reachable service-0x10 type-0 or H.265 codepath in the
public API. `kaiHEN`'s RO patch service restricts process-memory access to
applications and FS; it does not expose the GSV1 process handle, so patching
GSV1's bitmask needs a separate GSV1-root/process privilege primitive. Do not
replace the CPU fallback with an unverified GPU/MMIO path.

## Player service trial

The normal Switch 2 build requests slot 2 through the public decoder
service for 8-bit 4:2:0 HEVC Main at a known, supported frame rate. The
high-level SDK table has no HEVC work-size entry. The trial reserves
320 MiB of work memory, the requested NV12 image pools and a bounded
packet queue. It uses the same SDK submission, sync, copy and shutdown
operations as other codecs. A refusal ends the trial. No firmware changes
are made. The service can still reject every request on a given system.

FFmpeg converts the stream configuration and samples to Annex B. A failed
open keeps the original FFmpeg route. Until the first successful hardware
copy, the player retains up to 24 packets or 16 MiB. On an early submit
failure, a timeout, or exhausting that window without output, it opens the
software decoder with the filtered parameters and replays the packets in
decode order without seeking. Main10, Dolby Vision and PQ/HLG sources stay
on the existing software path to preserve color precision and metadata.

The standalone probe reports the raw service result for a synthetic
configuration. It cannot establish that a picture was decoded. Use the
moving SDR HEVC fixture and check displayed frames with
`hardware.py counters last-playback.json --expect hevcHardware`.
The host fixture in `console/tests/hevc_service.sh` exercises the startup
paths with a simulated service and real FFmpeg packets.

## Offline firmware status (2026-12-30)

The public 23.0.1 system update (`Firmware.23.0.1.zip`) contains encrypted
`NHR0` NCAs. Its header magic is plaintext at offset `0x200`, but the header
body and payload are encrypted; the key generation is ahead of the public
`prod.keys` sets (which stop at `master_key_16`), and `THZoria/Ounce_Firmware`
issue #1 confirms no keyset is available. `beetool`/hactool only handle the
older NCA3/Switch 1 hierarchy; Eglantine has no `NHR0` parser. The public
`ns2jb dump-firmware`/`OunceCake` tools dump decrypted code from a running
console, and `nx2_qemu` can boot those dumps under QEMU, but no public
decrypted dump was found.

Eglantine's Linux release can run a Switch 2 homebrew NRO without firmware (build/run steps are in `console/switch2/emulation/README.md`).
`console/switch2/emulation/probe` builds with `ounce-devkit:local` and ran
under `xvfb-run eden-cli`; its `s2probe.log` reported `hdrDisplay=none` and
`hevc=gated(...)`, with GSV TIPC 906 `OpenVideoSession` calls logged. Eglantine
is an HLE model, however, and has no H.265 decoder or GSV1 bitmask, so it
cannot test the hardware gate. Use it for build/NRO behaviour and API flow;
use the real GSV1 module or a console run for the gate itself.


## Root command 904 (ForSystem decoder path)

The GSV root has a separate `InitializeVideoDecoderContextForSystem` command
(904) that takes a `u32` and returns a `VideoDecoderCreatorSession`, plus
ForSystem image-pool commands 921/922. The public libounce client uses command
906 instead. `switch2_probe.h` now calls 901 (access), 904 with several
candidate inputs (0..4, `0xffffffff`, the low program ID and low ARUID), then
opens a decoder session and sends command 201 with codec slot 2. If any input
is accepted, the probe records the 201 result and finalizes the session. This
is the first test of whether the system decoder path bypasses the normal
codec bitmask. Eglantine stubs command 904 (result `0x1759`, no handle), so a
console run is required to tell whether this path is available to homebrew.
