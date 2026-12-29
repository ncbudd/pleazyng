#!/usr/bin/env python3
"""Check Pleazyng's pinned OpenAGC VM serialization adaptation."""

from pathlib import Path
import re
import sys


source = Path(sys.argv[1]).read_text()
if re.search(r"kernel_vm_operation_(?:lock|unlock)\s*\(", source):
    raise SystemExit("OpenAGC still calls unavailable kernel VM lock symbols")
if "#include <pthread.h>" not in source or "PTHREAD_MUTEX_INITIALIZER" not in source:
    raise SystemExit("OpenAGC VM operations are missing the process mutex")

operations = {
    "agcVmMapNamedSystemFlexibleMemory": "sceKernelMapNamedSystemFlexibleMemory",
    "agcVmMunmap": "sceKernelMunmap",
    "agcVmReleaseFlexibleMemory": "sceKernelReleaseFlexibleMemory",
    "agcVmAllocateDirectMemory": "sceKernelAllocateDirectMemory",
    "agcVmMapDirectMemory": "sceKernelMapDirectMemory",
    "agcVmReleaseDirectMemory": "sceKernelReleaseDirectMemory",
}
for wrapper, call in operations.items():
    match = re.search(
        rf"static int32_t {wrapper}\(.*?\n\}}",
        source,
        re.DOTALL,
    )
    if not match:
        raise SystemExit(f"Missing OpenAGC VM wrapper: {wrapper}")
    body = match.group()
    lock = body.find("agcVmOperationLock()")
    operation = body.find(call + "(")
    unlock = body.find("agcVmOperationUnlock()")
    if lock < 0 or not lock < operation < unlock:
        raise SystemExit(f"VM operation is not serialized: {wrapper}")

if source.count("agcVmOperationLock()") != len(operations):
    raise SystemExit("Unexpected OpenAGC VM lock count")
if source.count("agcVmOperationUnlock()") != len(operations):
    raise SystemExit("Unexpected OpenAGC VM unlock count")

print("Pinned OpenAGC Prospero VM operations use process-local serialization")
