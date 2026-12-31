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

`switch2_probe.h` reports `hevc=gated(in GSV1, no public codec case)` and the
live HDR status. It also probes codec slot 2 directly (`hevcRaw codec=2`) with
a 4K/30 `ViddecDecoderConfig` and a 320 MiB work buffer, so a console run
records the exact result from GSV1 command 201 before the CPU fallback is
used. A future hardware probe can use the GSV1 root creator and
`viddec` configure path with codec id 2 to capture the exact rejection Result
and then locate the bitmask in the matching GSV1 build. That work must keep
the CPU HEVC decoder as the shipping fallback until a privileged, versioned
allowance is implemented and qualified.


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
