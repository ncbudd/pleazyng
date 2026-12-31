# Switch 2 native HDR output

`prepare.py` calls `prepare_hdr.py` after the graphics overlay. The overlay adds
`native_hdr.c`, `native_hdr.h`, `hdr_output.c`, `hdr_output.h`, `hdr_policy.h`,
and the GL hooks in `gfx_gl.c`, `gfx_gl_switch.c`, `gfx.h`, `gfx.c`,
`main.c`, `app_settings.c`, `settings.c`, and `settings.h`. The player
Makefile gets `-Wl,--wrap=gsvCreateImage` and `-Wl,--wrap=vi2PresentLayer`.
`prepare.py` copies the files and `prepare_hdr.py` applies the source edits;
`switch2_probe.h` records the live VI2 status for hardware qualification.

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
folder; 30 successfully presented frames remove it. A normal exit before 30 frames
also removes the marker (via `plzHdrShutdown`), so a quick tester session is
not treated as a failure. If the app stops abnormally first, the next launch
removes the marker and skips HDR for that run, then retries.
`Settings -> Display -> Native HDR output` disables the path. A GSV format
rejection or presentation refusal falls back to SDR for the session.
Both EGL interval changes must succeed before the player accepts HDR,
even if GSV allocated an image. If the return to SDR fails, the player
retries at the next render boundary before allowing another HDR trial.
This also covers a lost display during compositor failure.

## Qualification still needed

`console/tests/hdr_policy.c` checks PQ conversion, the BT.2390 curve and
RGB10A2 packing. The compositor calculates the linear-light knee once per
pane and skips the PQ round trip for pixels below it. With EGL/GLES installed,
`console/tests/hdr_gles.c` reads packed pixels from a Mesa pbuffer. It checks
four Main10 panes, texture changes, mixed PQ and HLG, source clipping, the
highlight spline, display peak, SDR UI white and a UI-only frame.
A missing texture plane or a GLES error during composition retires the HDR
surface. The fixture exercises a missing UV plane and an invalid Y texture
binding. Neither can advance the 30-frame trial. The host test in
`console/tests/native_hdr.c` simulates the display and swapchain to verify
trial markers, failure of either interval change, display loss during
recovery after a failed draw, a change in peak brightness
and a refused VI2 presentation. `console/switch2/build.sh` also validates the video, GLES and native
HDR shaders with `glslangValidator` and builds the checked source with the
wrapped GSV symbols.

A console run must still verify the VI2 status values, TV HDR switch,
RGB10A2 scanout colours, low-latency transition between SDR and HDR frames,
and sustained 4K output. `switch2_probe` records `hdrStatus`, `peak`, and
`white` for that run. The full player NRO builds locally and boots to the
Eglantine GSV/GPU HLE stubs (`console/switch2/emulation/README.md`), while
Eglantine returns `hdrDisplay=none` for the bare probe; neither result
qualifies the TV path.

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
`hdrSwapFailures` counts failed HDR renders, failed swaps and refused presentations. Check the
TV and receiver independently for HDR signaling and correct colors.

### Four-pane HDR

The grid report records `hdrGridSwaps` and `hdrGridLongestGapMs` during
the common four-pane timing window. Only successful swaps containing
four HDR panes count. The timer includes the wait for the first such swap
and the gap from the last one to the final sample. UI-only, mixed SDR/HDR
and partial grids cannot fill a gap. The gap rounds up to milliseconds.

Run `python3 scripts/qa/hardware.py grid last-grid.json last-soak.json --fps 24 --require hevcSoftware baseTenBit nativeHdr`
for four PQ sources. The checker requires enough simultaneous HDR swaps
for the declared cadence and rejects gaps over 250 ms. Repeated frames
can count as swaps, so the separate per-pane source picture and timing
checks still apply. These measurements do not verify HDMI signaling.
