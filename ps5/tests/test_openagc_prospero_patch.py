#!/usr/bin/env python3
"""Check Pleazyng's pinned OpenAGC VM serialization adaptation."""

from pathlib import Path
import re
import sys
import unittest


OPERATIONS = {
    "agcVmMapNamedSystemFlexibleMemory": "sceKernelMapNamedSystemFlexibleMemory",
    "agcVmMunmap": "sceKernelMunmap",
    "agcVmReleaseFlexibleMemory": "sceKernelReleaseFlexibleMemory",
    "agcVmAllocateDirectMemory": "sceKernelAllocateDirectMemory",
    "agcVmMapDirectMemory": "sceKernelMapDirectMemory",
    "agcVmReleaseDirectMemory": "sceKernelReleaseDirectMemory",
}


def validate_source(source: str) -> None:
    if re.search(r"kernel_vm_operation_(?:lock|unlock)\s*\(", source):
        raise ValueError("OpenAGC still calls unavailable kernel VM lock symbols")
    if "#include <pthread.h>" not in source or "PTHREAD_MUTEX_INITIALIZER" not in source:
        raise ValueError("OpenAGC VM operations are missing the process mutex")

    for wrapper, call in OPERATIONS.items():
        match = re.search(
            rf"static int32_t {wrapper}\(.*?\n\}}",
            source,
            re.DOTALL,
        )
        if not match:
            raise ValueError(f"Missing OpenAGC VM wrapper: {wrapper}")
        body = match.group()
        lock = body.find("agcVmOperationLock()")
        operation = body.find(call + "(")
        unlock = body.find("agcVmOperationUnlock()")
        if lock < 0 or not lock < operation < unlock:
            raise ValueError(f"VM operation is not serialized: {wrapper}")

    if source.count("agcVmOperationLock()") != len(OPERATIONS):
        raise ValueError("Unexpected OpenAGC VM lock count")
    if source.count("agcVmOperationUnlock()") != len(OPERATIONS):
        raise ValueError("Unexpected OpenAGC VM unlock count")


class OpenAgcProsperoPatchTest(unittest.TestCase):
    def source_with_wrappers(self) -> str:
        functions = []
        for wrapper, call in OPERATIONS.items():
            functions.append(
                f"static int32_t {wrapper}(void) {{\n"
                "    if (agcVmOperationLock() != AGC_OK) return AGC_ERROR_INTERNAL;\n"
                f"    int32_t result = {call}(0);\n"
                "    return agcVmOperationUnlock() == AGC_OK ? result : AGC_ERROR_INTERNAL;\n"
                "}"
            )
        return (
            "#include <pthread.h>\n"
            "static pthread_mutex_t agcVmOperationMutex = PTHREAD_MUTEX_INITIALIZER;\n"
            "\n".join(functions)
        )

    def test_accepts_all_serialized_vm_wrappers(self) -> None:
        validate_source(self.source_with_wrappers())

    def test_rejects_unavailable_kernel_lock(self) -> None:
        with self.assertRaisesRegex(ValueError, "unavailable kernel VM lock"):
            validate_source(self.source_with_wrappers() + "\nkernel_vm_operation_lock();")


if __name__ == "__main__":
    if len(sys.argv) == 2:
        validate_source(Path(sys.argv[1]).read_text())
        print("Pinned OpenAGC Prospero VM operations use process-local serialization")
    else:
        unittest.main()
