# Switch 2 native HDR output

`prepare.py` calls `prepare_hdr.py` after the graphics overlay. The overlay adds
`native_hdr.c`, `hdr_output.c`, `hdr_policy.h`, and the GL hooks in
`gfx_gl.c`, `gfx_gl_switch.c`, `gfx.h`, and `main.c`.

## Interface facts

- VI2 command 104 returns `{u64 format; u16 peak; u16 unknown[3]}`. `format==2`
  is HDR output; commands are issued with `tipcDispatchInOut(vi2GetServiceSession(), ...)`
  using the `Vi2Display.name` returned by `nwindowGetVi2Display`.
- VI2 command 105 returns the paper-white value as a `u16`. HDR is usable only
  when `peak > white`.
- GSV `GsvImageLayout.pixel_format == 4` is `RGB10A2_PQ`. EGL still presents
  its scanout bytes as RGBA8, so the output shader packs 10-bit R/G/B and
  alpha=3 into each pixel: R bits 0-9, G bits 10-19, B bits 20-29.
- The link step wraps `gsvCreateImage` to substitute pixel format 4 while HDR
  is requested and wraps `vi2PresentLayer` to detect a refused presentation.
  Changing `eglSwapInterval` after `glFinish()` makes EGL recreate the surface
  images through the wrapper, matching the proven reference approach.

## Rendering

The UI is drawn into an RGBA8 offscreen target. While the display is in HDR
mode, HDR video frames are recorded instead of drawn into that target. A
single full-screen GLES3 pass composes up to four panes in linear BT.2020,
blends the UI (premultiplied gamma-space target) at the display paper white,
tone-maps each pane from its source peak to the reported display peak, and
packs BT.2020 PQ into RGB10A2. SDR frames are drawn through the existing SDR
shader into the target and encoded with the UI.

HDR starts only when HDR content is noted and the display reports HDR. The
first attempt writes `hdr.trial` (the binary version string) in the app config
folder; 30 successfully presented frames remove it. If the app stops first,
the next launch removes the marker and skips HDR for that run, then retries.
`Settings -> Display -> Native HDR output` disables the path. A GSV format
rejection or presentation refusal falls back to SDR for the session.

## Qualification still needed

The overlay compiles the shader and host-tests the PQ/curve/packing math. A
console run must verify the VI2 status values, TV HDR switch, RGB10A2 scanout
colours, low-latency transition between SDR and HDR frames, and sustained 4K
output. `switch2_probe` now records `hdrStatus`, `peak`, and `white` in its
detail string for that run.

## Playback evidence

With EGL and GLES development packages installed, the Switch 2 build runs
a Mesa pbuffer test against the prepared compositor. It checks four Main10
panes, changes texture assignments, reads the packed bytes back and verifies
SDR UI white and a UI-only frame. This isolates rendering from VI2 and HDMI.

Use `python3 scripts/qa/hardware.py counters last-playback.json --expect nativeHdr baseTenBit`
for a single Main10 source or `--expect nativeHdr fel tenBit` for FEL.
`nativeHdr` counts source frames selected while the HDR surface was active.
`toneMapped` counts SDR conversions and `unmappedTenBit` counts Main10
base frames sent to the ordinary SDR shader without mapping. The first HDR
frame requests a surface change on the next render. The check allows up to
two startup frames, requires at least 30 native source frames and rejects
subsequent fallback. `hdrSwaps` counts successful EGL swaps with one or more
HDR panes, including repeats. UI-only swaps cannot finish the trial.
`hdrSwapFailures` records failed swaps or refused presentation. Check the
TV and receiver independently for HDR signaling and correct colors.
