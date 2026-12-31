# Emulating the genuine PS5 14.22 kernel

The public `Redomic/PS5-1422-REHOST` harness boots the genuine 14.22 kernel
under patched QEMU and stops at `Device configuration finished.`. It ships no
kernel or hypervisor; the binaries used here were published in the
`pulpito-bc/disasm` repository.

## Inputs

| Artifact | Size | SHA-256 |
|---|---:|---|
| `kernel.elf` | 47,651,880 | `c2ee77967dfebe3b63d00670b3385ea7b3af264ebf2ff645fdb9ed4ec390b17d` |
| `hypervisor.elf` | 475,136 | `78f7223d364a46a786ee96ddbc1b3025d32767f765664b208e89c1c342411bb7` |
| `kernel_raw_1422.bin` (ELF padded to `0x3e72040`) | 65,478,720 | `c4c7928994976b3021a667791b65d8d9647ea3b9def0d21da06636e0da51326a` |

The raw image keeps the ELF header/padding at offset 0, then the loadable
segments in file order, zero-padded to the last segment's memory size. This
places the first kernel text page at raw offset `0x10000` (VA
`0xffffffff80210000`) and preserves the patch-table offsets.

## Harness supplements

The public harness snapshot needed two local additions; they are kept in the
scratch tree at `/home/keith/Documents/code/task-scratch/ps5-vsif-20261230`
because QEMU is GPL-2.0-only:

1. `harness/trampoline/cr3_sites.txt` was missing. Generate it from the raw
   image with all `mov %reg,%cr3` instructions in the kernel text range
   (`0xffffffff80210000`–`0xffffffff80ef0000`), one `0xADDR reg` line each.
   The boot used 20 sites; the GDB P14 graft needs at least the early
   `hammer_time_platform_init` CR3 switches.
2. The public `aeolia_hpet.c` only defines `aeolia-hpet` and `titania-f0`,
   while `session157r6.sh` instantiates `belize-glue` and `ari-stub`. Build
   those models from `docs/synthetic-register.md` S-53/S-57:
   `belize-glue` is `104d:90ec`, rev 1, class 0, with BAR4 `0x200000` and a
   QEMU HPET alias at BAR4+`0x111000`, a 32-vector 64-bit MSI cap at config
   `0x50`, plus PCIe endpoint and ARI capabilities; `ari-stub` takes the
   `device` property (`0x90c8`–`0x90cb`) and exposes BAR0 with PCIe/ARI caps.

Build QEMU 8.2.2 with `harness/qemu-device-models/hvmodel.patch`, those two
models, and `--disable-libnfs --disable-curl --disable-libiscsi --disable-libssh`
(to avoid host library-version drift). Then run:

```sh
export QEMU=/path/to/qemu-8.2.2/build/qemu-system-x86_64-hvmodel
export PS5_KERNEL_RAW=/path/to/kernel_raw_1422.bin
cd PS5-1422-REHOST/harness/boot
bash session157r6.sh
```

## Verified result

On 2026-12-30 the emulated kernel reached the same milestone as the public
evidence log:

```text
hpet_pci0: <Titania High Precision Event Timer> on pci1
Timecounter "HPET" frequency 12500000 Hz quality 950
Device configuration finished.
```

It then entered `start_init`, tried `/mini-syscore.elf`, and double-faulted
at `0xffffffff8045c167` (no root filesystem), matching the baseline run's
post-goal behaviour. The console contains the genuine `r230580/releases/14.22`
banner and build ID `dc496d74ef9d4813`.

## ICC config-ioctl patch test

The harness was also used to validate the exact instruction offsets for the
service-0x10 routing experiment in `ioctl__icc_configuration`:

- `0xffffffff8086ced0`: service byte `0x02` -> `0x10`
- `0xffffffff8086ced8`: type word `0x42` -> `0x00`
- `0xffffffff8086ce83`: payload lower-bound LEA displacement `-0x401` -> `-1`

The patched raw image still boots to `Device configuration finished.` with HPET
registered (`kernel_raw_1422_icc.bin`, SHA-256
`af9bcc504d98a1ca23576b8b18b7c3c4f61d6adfb8e0f97f2caf6ca12006e07a`). This
proves the offsets and that the unused ioctl path does not disturb boot. It
does **not** prove console kernel text is writable, and the ioctl's four-byte
payload prefix still ties payload bytes 2..3 to the length field, so it is not
yet a drop-in transport for arbitrary HDMI packets.

## Exact local build notes

The working build under `/home/keith/Documents/code/task-scratch/ps5-vsif-20261230` used:

```sh
curl -L -o kernel.elf https://raw.githubusercontent.com/pulpito-bc/disasm/main/kernel.elf
curl -L -o hypervisor.elf https://raw.githubusercontent.com/pulpito-bc/disasm/main/hypervisor.elf
sha256sum kernel.elf hypervisor.elf   # must match the table above
python3 - <<'PY'
from pathlib import Path
elf = Path('kernel.elf').read_bytes()
raw = elf + b'\0' * (0x3e72040 - len(elf))
Path('kernel_raw_1422.bin').write_bytes(raw)
b = bytearray(raw)
b[0x66ce83:0x66ce87] = b'\xff' * 4
b[0x66ced0] = 0x10
b[0x66ced8] = 0x00
Path('kernel_raw_1422_icc.bin').write_bytes(b)
PY
```

QEMU 8.2.2 was configured with
`--target-list=x86_64-softmmu --enable-debug --disable-docs --disable-werror
--disable-libnfs --disable-curl --disable-libiscsi --disable-libssh`,
then built with `ninja -C build qemu-system-x86_64`. The public harness's
`hvmodel.patch` was applied, and `hw/misc/aeolia_hpet.c` was extended with the
`belize-glue` and `ari-stub` models described above (registered with the
existing `aeolia-hpet`/`titania-f0` types). The resulting
`qemu-system-x86_64` is copied to
`qemu-system-x86_64-hvmodel` because `session157r6.sh` selects that name.

`harness/trampoline/cr3_sites.txt` must exist before the boot; generate it by
disassembling the raw image with base `0xffffffff80200000`, selecting every
`mov %reg,%cr3` between `0xffffffff80210000` and `0xffffffff80ef0000`, and
writing one `0xADDR reg` line per instruction. All other harness files come
from the pinned `Redomic/PS5-1422-REHOST` checkout. The harness creates a
temporary disk image, runs the GDB P14 graft, and leaves QEMU parked after
the serial marker; `pkill -f '^.*qemu-system-x86_64-hvmodel'` (with one QEMU
only) cleans up the emulator process.

The emulator has no real ICC mailbox/MMIO model, so it can verify kernel
boot, addresses, ioctl offset patches and dispatcher logic against the real
binary, but cannot prove that a console TV accepts a Dolby Vision packet or
that the helper's kernel writes are permitted. Those remain hardware tests.
