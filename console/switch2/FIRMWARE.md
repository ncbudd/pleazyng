# Switch 2 firmware and GSV1 acquisition notes

Checked 2026-12-30/31.

## Public artifacts located

- `THZoria/Ounce_Firmware` release `23.0.1`, asset
  `Firmware.23.0.1.zip` (802,633,597 bytes). It contains 449 `.nca` entries;
  larger entries such as `abddc4345bd629f592dd02f227bdbc.nca` are
  76,213,248 bytes. All sampled NCAs have plaintext magic `NHR0` at offset
  `0x200`, version `1` at `0x204`, followed by encrypted header/body data.
- `THZoria/NX_Firmware` publishes a `prod.keys` starting at the Switch 1
  hierarchy, stopping at `master_key_16`/key generation 15. The 23.0.1
  generation is absent; `THZoria/Ounce_Firmware` issue #1 (December 2026)
  confirms no public key set for it.
- `alula/beetool` (hactool fork) and the Switch 1 `hactool` hierarchy parse
  NCA3/Switch 1 containers only; neither parses `NHR0`.
- `ns2jb`'s `dump-firmware.cjs` and `OunceCake` dump decrypted system code
  from a running console. `moltusai-cmd/nx2_qemu` can boot such a dumped
  `nx2_exefs_dump`/`fs_code_all.bin` under QEMU, but includes no firmware.
- No public decrypted Switch 2 system-module archive, GSV1 `main`/NSO, or
  `0400000000000081` code dump was found on GitHub, the Internet Archive, or
  the community firmware links checked.

## Consequence

The GSV manager, GSV1, GSV2, GSV3, GSV4 and system applet NCA code cannot be
decrypted from the public update without console-derived keys. The remaining
ways to get a real GSV1 image are a console dump through kaiHEN/ns2jb or a
future key release. The probe built in `console/switch2/emulation/probe` is
ready to run against a console or a decrypted module image.
