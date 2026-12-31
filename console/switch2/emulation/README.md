# Switch 2 probe build and Eglantine emulation

This is the offline harness for checking Switch 2 homebrew and its service
assumptions without a console. It uses the public Eglantine Linux release and
an `ounce-devkit` build image made from the pinned devkitPro base.

## Build the probe NRO

```sh
# One-time: add libnx/libounce/libkaihen/ouncevk to the devkitPro image.
git clone --depth=1 https://github.com/ouncebrew/ounce-devkit.git /tmp/ounce-devkit
docker run --name ounce-devkit-build -v /tmp/ounce-devkit:/src:ro \
  devkitpro/devkita64:20260219 bash -lc 'cd /src && bash install.sh'
docker commit ounce-devkit-build ounce-devkit:local
docker rm ounce-devkit-build

docker run --rm -v "$PWD:/work" \
  -w /work/console/switch2/emulation/probe ounce-devkit:local \
  bash -lc 'source /opt/devkitpro/switch2vars.sh 2>/dev/null || true; make -j8'
```

The build produces `console/switch2/emulation/probe/s2probe.nro` (about 377
KiB). The probe exercises the same `switch2_probe.h` capability snapshot as
the app, including a direct raw codec-slot-2 probe through
`viddecOpenDecoder`/`viddecDecoderInitialize` (320 MiB work buffer) to capture
the GSV1 HEVC gate result on console, and writes its result to
`sdmc:/s2probe.log`.

## Run under Eglantine

Use the Linux x86_64 daily release. The 2026-12-30 release is `daily-20261230`.
Unpack it and create the writable directories it expects:

```sh
mkdir -p ~/.local/share/eglantine/{sdmc,load,dump,tas,nand/system/Contents/registered,nand/user/Contents/registered}
xvfb-run -a ./eden-cli -g "$PWD/console/switch2/emulation/probe/s2probe.nro"
cat ~/.local/share/eglantine/sdmc/s2probe.log
```

The observed 2026-12-30 run reached the app and logged:

```text
detail=hdrDisplay=none; h264 hw4k30=fail rc=0x58369; hevc=gated(in GSV1, no public codec case); vp9 hw4k30=fail rc=0x58369; av1 hw4k30=fail rc=0x58369; vp8 hw4k30=fail rc=0x58369; 4k60=rejected rc=0x58369; hevcRaw codec=2 init=0x58369 open=0x58369;
```

The probe also exercises GSV root command 904
(`InitializeVideoDecoderContextForSystem`) with candidate inputs and tries
codec slot 2 on any returned creator. Eglantine stubs 904 with result
`0x1759`/no handle, so those fields are meaningful only on a console.

Eglantine is an HLE emulator: it logs `OpenVideoSession`, `OpenViSession`, and
`OpenNvsrvSession`, but does not implement the H.265 codec case or the full
GSV1 codec bitmask. In the bare probe, `nwindowGetVi2Display` is also stubbed
out unless a VI2 layer has been opened, so `hdrDisplay=none` is an HLE limit,
not a console result. The NRO, the `switch2_probe.h` calls, and the log path
do run successfully; this is the harness to extend for HDR/GSV HLE tests.

## Firmware status

The public 23.0.1 system update consists of encrypted `NHR0` NCAs. Public
key sets stop before the 23.0.1 key generation, no public decrypted system
module dump was found in the repositories and archives checked, and neither
Eglantine nor `beetool` parses `NHR0`. `ns2jb`/`OunceCake` can dump decrypted
code from a running console, and `nx2_qemu` can run such a dump under QEMU,
but neither path works without console-derived data. Keep these two lanes
separate: Eglantine validates homebrew logic/API calls, while GSV1 bitmask
research needs a console dump or a future image format/key release.


## Full player build and smoke run

`console/switch2/build.sh` was also run locally to produce the complete
30 MiB `pleazyng-switch2.nro` (all host HEVC/FEL/podcast/party/HDR fixture
tests passed during the build). Launching it with the same Eglantine command
reaches the player's startup: GSV, VI2/GSV child sessions and fonts initialize,
then the app writes `sdmc:/config/pleazyng/pleazyng.log` with:

```text
Files in sdmc:/config/pleazyng
The GPU or the fonts couldn't start.
```

The emulator log shows the blocking HLE stubs (`nx2:gsv` TIPC 4/101 and
`OpenNvsrvSession` TIPC 1402) rather than a player build failure. Eglantine is
therefore usable as a fast build/probe harness; running the full UI requires
either richer GSV/GPU HLE or the console.
