# PS5 HDMI transmitter for Standard Dolby Vision

This is an experimental driver for **PS5 hardware running Linux**. The
Linux runner presents the packed picture from Pleazyng's embedded player.
The driver programs the internal HDMI converter. The Sony OS package
(PPSA98637) still has no VideoOut API for this operation. Its EDID and
tiled-carrier tests remain separate from a physical output claim.

## What the driver changes

The [PS5 Linux project](https://github.com/ps5-linux/ps5-linux-patches/tree/309a293991c1c619513d827a2cb5ac4dd685c2c0)
provides the AMD display integration, HDMI controller and the two converter
implementations. This patch extends its existing vendor InfoFrame slot.
The slot normally sends an HDMI Forum packet for automatic low latency mode
(ALLM). The driver reserves it for Dolby while the tunnel is active.

* Only the internal AMD display link receives the atomic Boolean
  `PS5_HDMI_DV_STANDARD`. The front USB-C port remains ineligible.
* The HDMI controller checks the current EDID for a Standard Dolby block,
  selectable full RGB range and a matching video descriptor. The AMD driver
  requires an unscaled linear XRGB8888 primary plane with no overlays,
  dithering, VRR, DSC, colour pipeline, display LUTs or static HDR. Only
  TMDS is supported. The console driver, EDID and available KMS modes
  must all admit the timing.
* During the muted modeset the controller programs the AVI and a 27-byte
  Dolby VSIF payload. It enables video after the plane update and a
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

Two hardware assumptions still need a link analyzer. The FLAVA3 controller
is expected to populate the checksum and preserve the RGB modeset's blank
AVI fields. VERDE is expected to accept all 30 bytes from version through
payload in its HF-VSIF buffer, including a software checksum, and acknowledge
the strict mute transaction. Both use register sequences derived from the
pinned upstream HDMI driver. Test each chip separately. Do not infer
licensing, proprietary display management or TV activation from these tests.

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
all ten candidate VICs, invalid displays, mixed ALLM/HDR state, unplug,
replug, command failure, failed rollback and failed unmute. It compares
the resulting bytes with the PS5 app's HDMI encoder and verifies the BCH
islands through the independent capture decoder. Timing candidates include
modes that a particular console may never advertise.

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
```

The three arguments give seconds, source fps and competing CPU workers.
The load test measures queueing, 12-bit packing, metadata verification and
simulated acknowledgement against a monotonic clock. Exit 3 means at
least one frame finished late. The test excludes video decode, actual
display scheduling and HDMI transmission. A late completion includes
scheduler delays and backlog. An over-budget picture exceeds the frame
period in its own processing interval.

### Host results on December 28, 2026

The two-minute runs below used two CPU workers in a shared x86-64
environment. No processing deadline was excluded. The worker threads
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

Start from Linux 7.3.8 with the pinned PS5 project's `linux.patch` and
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
