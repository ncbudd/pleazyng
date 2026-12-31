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
live HDR status. A future hardware probe can use the GSV1 root creator and
`viddec` configure path with codec id 2 to capture the exact rejection Result
and then locate the bitmask in the matching GSV1 build. That work must keep
the CPU HEVC decoder as the shipping fallback until a privileged, versioned
allowance is implemented and qualified.
