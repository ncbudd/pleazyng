# Switch 2 probe build and Eglantine emulation

This is the offline harness for building and smoke-testing Switch 2 homebrew
and its service assumptions without a console. It uses the public Eglantine
Linux release and an `ounce-devkit` image made from the pinned devkitPro base.
It is an HLE environment, not a GSV1/GSV firmware emulator; see
`console/switch2/FIRMWARE.md` for the firmware acquisition boundary.

## 1. Build the `ounce-devkit:local` image

```sh
git clone --depth=1 https://github.com/ouncebrew/ounce-devkit.git /tmp/ounce-devkit
docker run --name ounce-devkit-build -v /tmp/ounce-devkit:/src:ro \
  devkitpro/devkita64:20260219 bash -lc 'cd /src && bash install.sh'
docker commit ounce-devkit-build ounce-devkit:local
docker rm ounce-devkit-build
```

The 2026-12-31 build installed `libounce 20261127-1`,
`ouncevk 20261123.1-1`, and `libkaihen 20261201.1-1` on top of the pinned
`devkitpro/devkita64:20260219` image. The local image is about 3.3 GiB.

## 2. Build and run the probe

```sh
docker run --rm -v "$PWD:/work" \
  -w /work/console/switch2/emulation/probe ounce-devkit:local \
  bash -lc 'source /opt/devkitpro/switch2vars.sh 2>/dev/null || true; make -j8'
```

This produces `console/switch2/emulation/probe/s2probe.nro` (about 377 KiB).
The probe calls the same `console/switch2/switch2_probe.h` snapshot as the
player and writes its result to `sdmc:/s2probe.log`.

For Eglantine, use the Linux x86_64 daily release (2026-12-30 is
`daily-20261230`), create its writable directories, and run headless:

```sh
mkdir -p ~/.local/share/eglantine/{sdmc,load,dump,tas,nand/system/Contents/registered,nand/user/Contents/registered}
xvfb-run -a ./eden-cli -g "$PWD/console/switch2/emulation/probe/s2probe.nro"
cat ~/.local/share/eglantine/sdmc/s2probe.log
```

Observed 2026-12-31 result:

```text
detail=hdrDisplay=none; fw=23.0.0|NX; gsv904[0]=5977,h265=5977; gsv904[1]=5977,h265=5977; gsv904[2]=5977,h265=5977; gsv904[3]=5977,h265=5977; gsv904[4]=5977,h265=5977; gsv904[4294967295]=5977,h265=5977; gsv904[0]=5977,h265=5977; gsv904[81]=5977,h265=5977; h264 hw4k30=fail rc=0x58369; hevc=no SDK work-size entry; vp9 hw4k30=fail rc=0x58369; av1 hw4k30=fail rc=0x58369; vp8 hw4k30=fail rc=0x58369; 4k60=rejected rc=0x58369; hevcRaw codec=2 init=58369 open=58369;
```

Fields:

- `hdrDisplay=none` / `hdrStatus=...`: VI2 display discovery and commands
  104/105. Eglantine stubs `nwindowGetVi2Display` for the bare probe, so this
  is an HLE result, not a console result.
- `fw=23.0.0|NX`: `setsysGetFirmwareVersion` display version and platform.
- `gsv904[arg]=...,h265=...`: root command 904 (`InitializeVideoDecoderContextForSystem`)
  with candidate `u32` inputs (0–4, `0xffffffff`, low program ID, low ARUID).
  A successful 904 creator leads to command 201 with codec slot 2. Eglantine
  stubs 904 with `0x1759`/no handle; on a console this field distinguishes an
  unavailable system path from a codec-2 rejection.
- `gsv906unlimited=...`, `gsv905[0/1]=...`, `gsv902=...`: alternate creator
  routes (root 906 with resolution-unlimited, root 905 `u8` 0/1, root 902)
  with command-201 slot-2 results. Eglantine accepts the creator calls but
  its viddec session still returns `0x58369`/`0x1759`; only a console gives
  the GSV1 policy result.
- `h264/vp9/av1/vp8 hw4k30=...`, `4k60=...`: public `viddec` 4K30/60 trials.
- `hevc=no SDK work-size entry`: the public `ViddecCodec`/work table has no
  HEVC entry.
- `hevcRaw codec=2 init=... open=...`: direct `viddecOpenDecoder` +
  `viddecDecoderInitialize` with a synthetic 4K30 HEVC Main configuration and
  a 320 MiB work buffer. Eglantine fails at the viddec session (`0x58369`);
  a console reports the actual GSV1 gate result.

Eglantine logs `OpenVideoSession`, `OpenViSession`, and `OpenNvsrvSession`
and implements `nx2:gsv` TIPC 4/101/1402 as stubs. It does not implement the
H.265 codec case or the GSV1 bitmask, so it cannot validate the hardware gate.
It is useful for NRO build/ABI checks, probe flow, and GSV service-call
tracing.

## 3. Full player build and smoke run

`console/switch2/build.sh` was also run locally to produce the complete
30 MiB `pleazyng-switch2.nro` (latest build `0.1.3-hdr-shutdown`,
30,669,194 bytes, SHA-256
`434a4cf7e5e77856d523d5ac549136aa623dae2e0559301de5b53c27c75a6315`;
the preceding creator-routes build was
`796043a3456b41e0dc7d78858bb1f27f9dd5ecafd5535a69cf4ea0ca00357022`).
The build's host fixtures passed, including HEVC service rejection/fallback,
FEL, podcast, party relay, and HDR GLES readback. Launching the NRO with the
same Eglantine command reaches the player startup: GSV, VI2/GSV child sessions
and fonts initialize, then the app writes `sdmc:/config/pleazyng/pleazyng.log`:

```text
Files in sdmc:/config/pleazyng
The GPU or the fonts couldn't start.
```

The emulator log shows the blocking HLE stubs (`nx2:gsv` TIPC 4/101 and
`OpenNvsrvSession` TIPC 1402), not a player build failure. Running the full
UI needs richer GSV/GPU HLE or the console; the NRO build and probe path are
reproducible without either.

## 4. Firmware boundary

The official 23.0.1 update contains encrypted `NHR0` NCAs, public key sets
stop before its key generation, and neither Eglantine nor `beetool` parses
`NHR0`. `ns2jb`/`OunceCake` can dump decrypted system code from a running
console, and `nx2_qemu` can run that dump under QEMU, but no public decrypted
GSV1 dump was located. Keep the lanes separate: Eglantine validates
homebrew logic/API flow; GSV1 bitmask research needs a console dump or a
future image format/key release.
