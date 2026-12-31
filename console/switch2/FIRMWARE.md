# Switch 2 firmware and GSV1 acquisition notes

Checked 2026-12-30/31. This records what is publicly obtainable offline, what
is not, and what a future console dump must contain.

## Official update

- Repository: `THZoria/Ounce_Firmware`.
- Release tag: `23.0.1`.
- Asset: `Firmware.23.0.1.zip` (802,633,597 bytes).
- Archive layout: 449 `.nca` entries. Sampled large entries include
  `abddc4345bd629f592dd02f227bdbc.nca` (76,213,248 bytes). All sampled entries
  start with encrypted data and have plaintext `NHR0` at offset `0x200`,
  version `1` at `0x204`, then encrypted header/body fields. They are not
  parseable by the Switch 1 NCA3 tooling.

## Key and container status

- `THZoria/NX_Firmware` publishes a `prod.keys` whose newest master key is
  `master_key_16` (key generation 15); it cannot decrypt the 23.0.1
  generation.
- `THZoria/Ounce_Firmware` issue #1 (December 2026) reports that no public
  Switch 2 key set is available and that `ns2jb` cannot dump the private keys
  needed for public decryption.
- The Internet Archive and GitHub sources sampled in December 2026 had no
  Switch 2 key set or decrypted `NHR0` firmware dump. The `eglantine-prod-keys`
  archive item was an unrelated image, not keys.
- `alula/beetool` and the Switch 1 `hactool` hierarchy parse NCA3 containers
  only. Neither parses `NHR0`; Eglantine's NCA parser also has no `NHR0`
  case.
- Raw update NCAs contain the system titles as encrypted data, so the GSV
  manager and GSV1..4 code cannot be extracted by unpacking the public zip.

## Console-derived extraction options

1. **`ns2jb` `dump-firmware.cjs`**: runs on a modified console, reads
   accessible system-program code through the console's CodeFS service.
2. **`OunceCake`**: a fuller console firmware dump tool that exports system
   title ExeFS/RomFS and was used for Switch 2 firmware research. It requires
   a console with the exploit chain.
3. **`moltusai-cmd/nx2_qemu`**: boots such a decrypted `nx2_exefs_dump`
   (`fs_code_all.bin`, etc.) under QEMU ARM64, but ships no firmware or
   dumps. It is the emulation consumer for a console-derived dump, not an
   offline decryption path.

The GSV1 title is `0400000000000081` (system program). A usable dump needs at
least its `main` NSO/ExeFS and matching build identity, plus the GSV manager
(`0400000000000080` and related) if the gate crosses process boundaries.
`pulpito-bc/disasm`-style disassembly of `main` would let us locate the
codec-slot-2 check at command `201` and a versioned skip/allow patch.

## Already available replacement: probe

`console/switch2/emulation/probe/s2probe.nro` runs on a console without any
firmware dump. Its `sdmc:/s2probe.log` records firmware version, GSV command
`904` ForSystem results, direct codec-slot-2 command `201` results, and the
public 4K30/60 decoder trials. That is the minimum evidence needed to decide
whether the ForSystem path bypasses the normal bitmask or whether GSV1
itself must be dumped and patched.
