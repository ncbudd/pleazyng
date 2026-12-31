# PS5 Dolby Vision firmware qualification

The firmware decision, display readiness, controller acceptance and signal received by the TV are separate observations. Record each one for the same console, installed package, input and playback session. Keep the original playback export and independent capture together with the build commit, firmware build, console model, TV, input and refresh rate. Redact account and server data before sharing reports.

## Current baseline

The [13.60 test record](vendor-path.md#sony-os-icc-helper-transport) documents controller acceptance and a Dolby Vision picture reported on the LG C6. The last saved playback measurements did not establish that the automatic player route produced that picture. A new synchronized session is required. Shared controller access is now gated by the helper's kernel ICC availability/mutex quiesce and a single-helper file lock; a kernel slow path that already passed availability and shutdown/suspend senders remain a documented boundary because no service-0x10 type-0 ioctl exposes the kernel dispatcher to the helper.

The bundled driver ships separate 13.60 and 14.xx helpers. The 14.xx layout is statically derived from the 14.22 kernel and accepts 14.00, 14.10, 14.20 and 14.22; those versions still need per-firmware display ownership and packet acceptance qualification before being called hardware-demonstrated. Unknown versions use compatibility playback. Keep automatic FEL processing and fallback enabled while testing. A successful 14.22 game mode test measures ALLM only.

## Check an export

Save playback measurements before starting the movie and again during and after playback. Give each export a separate filename. Use the full playback report for the following command. The shorter display check is a rehearsal.

```sh
python3 -B ps5/hdmi/vendor_path.py readiness pleazyng-playback.json
```

- `driverFirmwareStatus` reflects the bundled driver's startup check. `eligible` still requires a usable display and a registered driver. `unknown` means the version was unreadable. `unsupported` means the installed build does not support that firmware. `unreported` preserves older exports without inferring a firmware version.
- For 14.00, 14.10, 14.20 and 14.22, the checker accepts both current eligibility reports and older unbound fallback reports. It preserves the decision recorded by the installed build. No other 14.xx release is eligible. Build suffixes are preserved in `driverStartupFirmware`. Eligibility alone never verifies a signal.
- `ready` describes an available offer. Once a session takes the offer, look for `armed` or `submitted`. A stopped session may have a different current state.
- Confirm ordinary playback continues on unsupported firmware. Record the actual output and any missed deadlines. A rehearsal, an ALLM transition or an HDR10 picture cannot establish native Dolby Vision.
- For a supported session, compare the automatic playback report with [independent HDMI observations](vendor-path.md). Save confirmation from the same display session. Use the complete trace and RGB measurements for picture integrity.

```sh
python3 -B ps5/hdmi/vendor_path.py onboard stopped.json --windows windows.json --require-automatic
```

The three capture windows cover output before, during and after playback. The transition check alone does not verify a complete movie, sustained playback or accurate proprietary display management.

## Check automatic playback after stopping

Play a movie through automatic selection, stop it normally, then choose
**Playback diagnostics → Save measurements** before starting another movie
or rehearsal. Preserve the exported file before saving another report.

```sh
python3 -B ps5/hdmi/vendor_path.py session pleazyng-playback.json
```

The session check uses the display offer generation and EDID length saved
at automatic selection. It checks the first accepted flip marker and three
replies at reveal against the final picture count and five replies after
handback. These measurements survive a normal stop until another session
replaces them. The live controller can already be idle when the report is
saved. An offer records a candidate display, not an independent observation
of the television. No raw EDID is added to this history.

This command requires a new report with managed driver accounting.
Older reports remain usable with the readiness and onboard checks.
A successful session check establishes consistency of the app's report.
It leaves hardware verification, packet transition and raster verification
false. Use the synchronized capture checks above to test actual HDMI output.


## Offline 14.22 kernel emulation

`ps5/hdmi/emulation.md` records a reproducible QEMU rehost of the genuine
14.22 kernel, and `ps5/hdmi/icc-14.22.md` maps its ICC dispatcher, ioctls and
the userland arbitration constraints. It reaches the kernel banner with build ID
`dc496d74ef9d4813`, registers the Titania HPET (`quality 950`), and prints
`Device configuration finished.` before the expected missing-root double
fault. The service-0x10 config-ioctl patch bytes were boot-tested there; the
emulation does not replace hardware qualification of the helper or TV.
