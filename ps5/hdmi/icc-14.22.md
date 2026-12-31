# PS5 14.22 ICC dispatch, ioctl and arbitration map

This map comes from the public `pulpito-bc/disasm` `kernel.elf`
(`c2ee77967dfebe3b63d00670b3385ea7b3af264ebf2ff645fdb9ed4ec390b17d`),
its 14.22 Ghidra decompilations, and a QEMU boot of the raw image to
`Device configuration finished.` (see `ps5/hdmi/emulation.md`). Addresses are
for the fixed 14.22 base `0xffffffff80210000`.

## Global state

| Location | Meaning |
|---|---|
| `0xffffffff83e2f438` | global ICC availability byte (`g_icc_is_available`; state-8) |
| `0xffffffff83e2f440` | `g_icc` state pointer |
| `state+0x08` | port type selector: nonzero uses memory-mapped register access, zero uses `in/out` port I/O |
| `state+0x10` | ICC register base (`base+0x7f0` SOW, `base+0x7f4` SOR; the frame/header slots start at `base+0x800`) |
| `state+0x18` | doorbell/port object; `+0x08` flag and `+0x10` base used by the helper's status read |
| `state+0x58` | `struct mtx` base; lock word is `state+0x70` (unlocked = 0) |
| `state+0x78` | condition variable used for the busy wait |
| `state+0x1080` | busy byte, set by the dispatcher after locking and waiting for busy=0 |
| `state+0x1081` | slow-path selector (routes requests to `icc_query_wait_response`) |
| `state+0x1082` | critical/query-reject flag checked by `icc_msg_dispatch_locked` |
| `state+0x1083` | `icc_set_flag_4227` / `icc_get_flag_4227` (decimal offset 4227) |
| `state+0x1084` | crash/power flag checked by the dispatcher and slow path |

`0xffffffff80c52440` (`icc_dispatch_top_level_tree`) starts with:

```asm
cmpb $0, 0xffffffff83e2f438      ; unavailable -> print and return 6
mov  g_icc(%rip), %rax
cmpb $0, 0x1081(%rax)            ; any of these
jne  icc_query_wait_response     ; routes to 0xffffffff80c52f40
cmpb $0, 0x1084(%rax)
jne  icc_query_wait_response
cmpb $0, 0x1082(%rax)
je   icc_msg_dispatch_locked     ; normal path 0xffffffff80c524a0
jmp  icc_query_wait_response
```

## Dispatcher and sender functions

| Address | Function | Role |
|---|---|---|
| `0xffffffff80c52440` | `icc_dispatch_top_level_tree` | availability/flag routing above |
| `0xffffffff80c524a0` | `icc_msg_dispatch_locked` | locks `state+0x70`; waits while `+0x1080` busy via `cv_wait(state+0x78, state+0x58)`; sets busy; rejects `+0x1082`/`+0x1084`; builds/sends mailbox frames |
| `0xffffffff80c52f40` | `icc_query_wait_response` | slow path used when `+0x1081`/`+0x1082`/`+0x1084` is set; same mailbox states, no rejection from `+0x1082` |
| `0xffffffff80c53680` | `icc_send_msg_and_poll_reply` | polls SOW/SOR/reply status and validates checksum/id |
| `0xffffffff80c53900` | `icc_send_msg_port_io` | selects memory/port I/O register access and emits one frame |
| `0xffffffff80c53c50` | `icc_recover_status_via_port_io` | recovery status read |
| `0xffffffff80c53d60` | `icc_send_msg_c53d60` | entry helper checking availability and flags before dispatch |
| `0xffffffff80c53ea0` | `icc_exec_locked_cmd` | command helper called with a locked state |
| `0xffffffff80c53f60` | `icc_is_available` | reads global availability |
| `0xffffffff80c53f70` | `icc_reset_and_mark_ready` | resets state and marks the global available |
| `0xffffffff80c54070` / `0x80c54090` | `icc_set_flag_4227` / `icc_get_flag_4227` | state+0x1083 flag |
| `0xffffffff80c54f80` | `g_icc_is_available` | global availability accessor |

## Caller-reachable ICC ioctls

| Address | Handler | Request shape |
|---|---|---|
| `0xffffffff80d00970` | `ioctl__icc_hdmi` | `0xc401c302` builds service `0x10` type `0x101`, 1-byte input and 0x400-byte reply; `0x4001c301` builds service `0x10` type `0x100`, no payload; both call `icc_dispatch_top_level_tree` |
| `0xffffffff8086cbd0` | `ioctl__icc_configuration` | `0x8404921a` builds service `2` type `0x42` with a variable payload (minimum 0x401 bytes); `0xc404921b` builds type `0x43`; calls the dispatcher |
| `0xffffffff8064e1c0` | `ioctl__icc_indicator` | calls `icc_send_msg_c53d60` with service `9` and 0/1/2-byte payloads |

No user-reachable ioctl builds an arbitrary service-0x10 type-0 request with
a caller-chosen payload. `icc_configuration` is the only variable-size path,
and its four-byte prefix uses payload bytes 2..3 as the length; the three
instruction patches at `0xffffffff8086ced0` (service), `0xffffffff8086ced8`
(type) and `0xffffffff8086ce83` (minimum length) were boot-tested in emulation,
but that path still cannot carry an arbitrary HDMI packet without additional
code changes.

## Arbitration consequence

The helper cannot hold the kernel mutex (`mtx_lock_sleep_fast_path` is a
kernel function) and must not hold `state+0x1080` busy itself: a kernel caller
that sees busy=1 sleeps on `cv_wait(state+0x78, state+0x58)`, and a userland
helper cannot broadcast that condition variable. The safe userland protocol
is therefore:

1. reject if availability is not 1 or any of `+0x1081`, `+0x1082`, `+0x1084`
   is active;
2. clear only `0xffffffff83e2f438` so new kernel callers return 6 before the
   mailbox;
3. wait for `state+0x70` (mutex lock word), `+0x1080` busy, SOW and SOR to be
   idle for fifteen 100-us samples;
4. send directly, then restore the availability byte.

A kernel sender that already passed the availability check before step 2 can
still race; the quiet mutex/busy/register window narrows it but true
in-kernel arbitration would need a kernel dispatcher operation. The helper's
`flock` (`/tmp/pleazyng-icc-helper.lock`) serializes Pleazyng helpers only.

## Generic sender vs user-reachable wrappers

`icc_send_msg_c53d60` (`0xffffffff80c53d60`) is a generic frame builder:
arguments are `(request_buffer, service, type, payload, payload_len,
reply_buffer, reply_len)`. It accepts at most `0x7e5` input and `0x7e3`
reply bytes, zeroes the 0x7f0-byte header, sets byte 1 to service, word at
+2 to type and word at +8 to payload_len+12, copies the payload at +12 and
routes to the same two dispatch paths after checking the global availability
and flags. No user ioctl calls it with an arbitrary service/type and large
payload: `ioctl__icc_indicator` uses service 9 with 0..2-byte payloads,
`ioctl__icc_hdmi` builds fixed service-0x10 type-0x100/0x101 requests, and
`ioctl__icc_configuration` hardcodes service 2/type 0x42/0x43 with a 4-byte
payload prefix tied to the length field.

`icc_msg_dispatch_locked` (`0xffffffff80c524a0`) is the normal locked sender.
Disassembly shows it calls `mtx_lock_sleep_fast_path(state+0x70)`, waits while
`state+0x1080 == 1` using `cv_wait(state+0x78, state+0x58)`, then sets
`state+0x1080 = 1`, rejects active `state+0x1082`/`state+0x1084`, and
delegates to `icc_send_msg_port_io` (`0xffffffff80c53900`) and
`icc_send_msg_and_poll_reply` (`0xffffffff80c53680`). The clear-busy path is
inside those functions and wakes the condition variable. Because a userland
helper cannot call `mtx_lock_sleep_fast_path` or `cv_broadcast`, it cannot use
`state+0x1080` as its own gate without risking a permanently sleeping kernel
caller.

`icc_query_wait_response` (`0xffffffff80c52f40`) is the slow path taken by
the dispatcher when any of `+0x1081`, `+0x1082` or `+0x1084` is nonzero. It
still locks and uses the mailbox; that is why writing `+0x1082` is not a safe
userland gate.

## Helper and tests

The userland helper `ps5/dv-helper/dv_helper.c` implements the only safe
userland protocol described above: reject active power/query flags, clear
availability, require mutex lock word/busy/SOW/SOR quiet for fifteen 100-us
samples, write the mailbox directly, and restore availability. The exclusive
`flock` name is `/tmp/pleazyng-icc-helper.lock`. `ps5/tests/test_dv_helper_source.py`
guards the important invariants (no write to `state+0x1082`; checks on
`0x1081`/`0x1084`; mutex and quiet sampling; file lock). The application
driver's `dv owner:` log lines remain the qualification evidence to collect
on a real console. Static/emulated validation in this repository stops at
proving the kernel boot, addresses, state layout and patch offsets; actual
ICC mailbox/HDMI behavior still requires hardware.
