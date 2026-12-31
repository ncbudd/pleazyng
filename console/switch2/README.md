# Switch 2 port notes

The Switch 2 client is built from the pinned KaiVideo/ounce-devkit sources by
`console/switch2/build.sh` with the overlays applied through
`console/switch2/prepare.py`.

## Documents

- [HDR.md](HDR.md) — native VI2/GSV RGB10A2_PQ rendering, trial/fallback,
  settings, shader/pixel tests and the hardware qualification checklist.
- [HEVC.md](HEVC.md) — public `viddec` codec surface, GSV1 H.265 gate,
  ForSystem command `904`, player slot-2 trial/fallback and probe matrix.
- [FIRMWARE.md](FIRMWARE.md) — public 23.0.1 firmware/tooling inventory,
  `NHR0` encryption boundary and console-derived dump options.
- [emulation/README.md](emulation/README.md) — reproducible Eglantine probe
  and full-player build/smoke-run harness, with observed logs.

## Build and test entry points

- `console/switch2/emulation/probe` — standalone probe NRO for the emulator
  and console (`console/switch2/switch2_probe.h`).
- `console/switch2/prepare_hdr.py`, `native_hdr.c`, `hdr_output.c`,
  `hdr_policy.h` — native HDR overlay.
- `console/switch2/hevc_service.h`, `prepare_hevc.py` — HEVC slot-2 trial and
  software replay overlay.
- `console/tests/hdr_policy.c`, `console/tests/hdr_gles.c`,
  `console/tests/hevc_service.c` — host-side checks used by the build.
- `console/test.sh` — host console checks; `console/switch2/build.sh <version>
  <out-dir>` — full cross-build and host fixtures.
