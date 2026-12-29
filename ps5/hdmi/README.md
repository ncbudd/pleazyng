# PS5 Linux HDMI output for Standard Dolby Vision, HDR10+ and HDR10

This is an experimental driver for **PS5 hardware running Linux**. The
Linux runner presents the packed picture from Pleazyng's embedded player.
The driver programs the internal HDMI converter. For the Sony OS package
(PPSA98637), we have yet to identify a VideoOut call for this operation. Its EDID and
tiled-carrier tests remain separate from a physical output claim.

See [vendor packet investigation](vendor-path.md) for the compatible
PS5 Pro kernel, Sony OS interface search and offline analysis of analyzer
captures. The player supports either Linux driver independently.

## What the driver changes

The [PS5 Linux project](https://github.com/ps5-linux/ps5-linux-patches/tree/309a293991c1c619513d827a2cb5ac4dd685c2c0)
provides the AMD display integration, HDMI controller and the two converter
implementations. On FLAVA3 the driver disables the HDMI Forum automatic low
latency mode (ALLM) packet and uses the legacy vendor slot for Dolby.
It follows [Bryan Hoban's PS5 Pro implementation](https://github.com/dangerouslaser/linux-ps5/commit/b67d95f52056e8102728534c6cad96c31e5b75e5).
VERDE uses a separate experimental layout derived from its ALLM path.

* Only the internal AMD display link receives the atomic Boolean
  `PS5_HDMI_DV_STANDARD`. The front USB-C port remains ineligible.
* The HDMI controller checks the current EDID for a Standard Dolby block,
  selectable full RGB range and a matching video descriptor. The AMD driver
  requires an unscaled linear XRGB8888 primary plane with no overlays,
  dithering, VRR, DSC, colour pipeline, display LUTs or static HDR. Only
  TMDS is supported. The console driver, EDID and available KMS modes
  must all admit the timing.
* During the muted modeset the controller programs the AVI and a 27-byte
  Dolby VSIF payload for modern receivers. For earlier receivers, the
  dedicated FLAVA3 driver selects an extended 24-byte HDMI 1.4b VSIF at
  2160p. It takes the timing and format from the same EDID generation.
  VERDE rejects the earlier format. Video starts after the plane update and a
  vblank. Readback depends on acknowledged commands and the current
  display connection. A page flip alone cannot establish sink reception.
* A failed transfer revokes the pending enable. If cleanup also fails the
  slot stays reserved until disabled. A disconnect schedules cleanup on a
  worker. An old worker cannot disable a newer connection. A normal modeset
  rebuilds the output settings and ALLM policy.
* Pleazyng uses its existing Wayland lease. The compositor must offer the
  HDMI output and grant a primary plane and CRTC. A desktop that owns the
  only display and offers no lease will continue compatible playback.
  The driver does not take over that desktop. TV-led 24 fps can use a
  matching 60 Hz timing when a native cadence is unavailable.

The FLAVA3 vendor checksum is now written by software. The AVI checksum
and blank AVI fields still depend on the RGB modeset and the converter.
The [PS5 Pro report](https://github.com/dangerouslaser/linux-ps5/blob/6f8475536ac7002bc72f8ab77d925ed19a7d391c/README.ps5.md)
describes a working LG B4 setup with another player and Linux tree. It also
reports a loss of Dolby Vision after nine seconds with AC3 passthrough.
Include PCM and AC3 runs over 30 seconds in qualification, with a TrueHD
control when available. Record the HDMI packets and the TV metadata CRC
status throughout. VERDE still needs evidence that its eight-byte ALLM
sequence extends to 30 bytes and that the strict mute command works. Test each chip separately. Do not infer
licensing, proprietary display management or TV activation from these tests.

## Dynamic PQ fallback on FLAVA3

The internal connector also exposes the 27-byte `HDR10PLUS_VSIF` blob
interface used by [LibreELEC-Hades](https://github.com/hadesdevls/LibreELEC-Hades/commit/a62e1de519dbd1c9524428f6413e69947413f653).
The application measures the reconstructed PQ picture before submitting
the framebuffer. The kernel accepts only generated Profile A for the
advertised application version (0 or 1), with static PQ metadata and an
unscaled XR30 primary plane. A Dolby block is optional for this path.
The link must support deep colour. The 12 bpc ceiling allows the TMDS
4:2:2 transport while keeping 10-bit source pixels.

The controller suppresses ALLM, keeps the static DRM InfoFrame running
and writes one checksummed vendor packet before each plane update. A
successful write reads back the submitted blob ID. Zero for a requested
blob means that the controller acknowledged removal on the same live PQ
connection. The player verifies the static metadata and link settings
before continuing with plain HDR10. A failed cleanup, stale ID or changed
display invalidates the transaction. VERDE rejects this dynamic path
until simultaneous static and dynamic signalling is established.

Measure the delay between each packet and the corresponding picture with
an HDMI analyzer. The simulation does not establish that they latch at
the same vblank. Check an HDR10+ to HDR10 transition and restoration of
ALLM on exit, including disconnect during a write.

## Run the emulator without a console

Use the pinned PS5 Linux patch as a local input. No kernel build, DRM
device, console, privilege change or display is needed. From the Pleazyng
checkout, with the PS5 Linux repository in an adjacent directory, run

```sh
git -C ../ps5-linux-patches show 309a293991c1c619513d827a2cb5ac4dd685c2c0:linux.patch > /tmp/ps5-linux-dv.patch
python3 -B ps5/hdmi/emulate.py /tmp/ps5-linux-dv.patch
```

The host test verifies the input digest, extracts the controller's real
I²C command serializer and compiles it with the same display headers used
by the kernel. An emulated endpoint parses the resulting ICC bytes and
models packet RAM, masks and latch commands. The test checks both chips,
ten modern and five legacy timings, invalid displays, mixed ALLM/HDR state, unplug,
replug, command failure, failed rollback and failed unmute. It compares
the resulting bytes with the PS5 app's HDMI encoder and verifies the BCH
islands through the independent capture decoder. Timing candidates include
modes that a particular console may never advertise. The FLAVA3 test also
feeds 48 changing measurements from the Linux player through the driver
and checks the emitted bytes, checksum, ordering and static HDR rollback.

For the picture path, pass a built PS5 FFmpeg source directory containing
`libavutil/libavutil.a`, or set `PS5_LINUX_PATCH` before running
`ps5/tests/dv_pinned.sh`. The additional check processes 24 actual 4K
carrier buffers through the PS5 queue, then models 60 refreshes per chip
with 3:2 cadence. Each held prefix must stay identical. The decoder checks
all three metadata copies, CRCs and metadata IDs. These are synthetic
pictures and simulated refresh timestamps.

```sh
python3 -B ps5/hdmi/emulate.py /tmp/ps5-linux-dv.patch --ffmpeg "$FFMPEG"
c++ -std=c++17 -pthread -O3 -I"$FFMPEG" -ffunction-sections -fdata-sections \
  ps5/tests/dv_load.cpp "$FFMPEG/libavutil/libavutil.a" -Wl,--gc-sections -o /tmp/ps5-dv-load
/tmp/ps5-dv-load 120 24 2
/tmp/ps5-dv-load 120 60 2
/tmp/ps5-dv-load 120 24 2 --pipeline
/tmp/ps5-dv-load 120 60 2 --pipeline
```

In pipeline mode the decoder prepares up to three full-resolution rasters
ahead of the presentation thread. This costs up to 31.6 MiB per UHD slot,
replacing the 23.7 MiB raw source in that slot. A released raster can be
reused. The timing report separates initial buffering and the subsequent
presentation deadline. Queue waits count against that deadline. The serial
control includes the entire conversion in each presentation interval.
Both modes validate changing source samples and exact flip tickets.
Select `hdr_soak` in Native patch stacks or include `[ps5-soak]` on a
matching push to measure the two-minute pipeline at 24 and 60 fps.
The jobs warn on missed deadlines and fail on incorrect output.

The three arguments give seconds, source fps and competing CPU workers.
The load test measures queueing, 12-bit packing, metadata verification and
simulated acknowledgement against a monotonic clock. Exit 3 means at
least one frame finished late. The test excludes video decode, actual
display scheduling and HDMI transmission. A late completion includes
scheduler delays and backlog. An over-budget picture exceeds the frame
period in its own processing interval.

### Host results on December 28, 2026

These measurements predate the FLAVA3 slot correction. The two-minute
runs below used two CPU workers in a shared x86-64 environment. No processing deadline was excluded. The worker threads
and host scheduling varied between trials. The result fails the zero
late-frame criterion at both rates.

| Source | Pictures | Median | p95 | p99 | Processing over budget | Late with scheduling |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| 24 fps | 2,880 | 9.11 ms | 33.01 ms | 105.92 ms | 124 | 295 |
| 60 fps | 7,200 | 6.08 ms | 16.07 ms | 63.64 ms | 342 | 1,325 |

Both simulated controllers produced all ten expected packet pairs.
The carrier check observed 23 metadata changes in 24 pictures per chip.
The PS5 FFmpeg tests passed for Profile 5, Profile 8, Profile 7 MEL and
FEL, including tiled output and seek recovery. The three kernel objects
compiled against the pinned source. The full kernel and console boot
remain untested.

## Build the kernel components

Use a fresh tree if you installed the previous headers. The helper refuses
to overwrite a different revision. Start from Linux 7.3.8 with the pinned PS5 project's `linux.patch` and
`.config` applied as in its build instructions. Point `KERNEL` at that
source directory. The helper checks preimages and postimages and will
refuse an unfamiliar source tree. It never installs or boots a kernel.

```sh
python3 ps5/hdmi/apply.py "$KERNEL" --check
python3 ps5/hdmi/apply.py "$KERNEL"
make -C "$KERNEL" olddefconfig
amd=drivers/gpu/drm/amd/amdgpu/../display/amdgpu_dm
make -C "$KERNEL" drivers/ps5/hdmi.o "$amd/amdgpu_dm.o" "$amd/amdgpu_dm_connector.o"
```

The patch and HDMI headers form a separate GPL-2.0-only Linux driver
extension. The application uses the public DRM userspace interface.
For physical qualification, compare the active RGB raster and both
InfoFrames using the [HDMI capture checks](../../docs/maintainers/hdmi-capture.md).
Test switching to HDR10 and SDR, seek, unplug, reconnect and teardown.
Record firmware, chip, EDID capabilities, refresh, lease and engine versions.

## Upstream sources

[@dangerouslaser](https://github.com/dangerouslaser) demonstrated the
[FLAVA3 packet slot](https://github.com/dangerouslaser/linux-ps5/commit/b67d95f52056e8102728534c6cad96c31e5b75e5).
[@Slip-Up](https://github.com/Slip-Up) contributed the
[FLAVA3](https://github.com/ps5-linux/ps5-linux-patches/pull/63) and
[VERDE](https://github.com/ps5-linux/ps5-linux-patches/pull/81)
driver work in PS5 Linux. See [attribution](../../UPSTREAM_ATTRIBUTION.md).
