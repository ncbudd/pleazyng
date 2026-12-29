#!/usr/bin/env python3
"""Adapt the pinned OpenAGC Prospero backend to a packaged PS5 game app."""

from pathlib import Path
import sys


GUARD = "PLEAZYNG_APP_KERNEL_CREDENTIAL_GUARD"
REGISTRY_GUARD = "PLEAZYNG_APP_DIRECT_BACKEND_ONLY"


def prepare(openagc_root):
    root = Path(openagc_root)
    driver = root / "src/driver_prospero.c"
    source = driver.read_text()
    if GUARD not in source:
        start_marker = "int32_t agcProsperoPrepareGpuCredentials(void)\n{"
        end_marker = "\nint32_t agcProsperoGetRuntimeProfile"
        if source.count(start_marker) != 1 or source.count(end_marker) != 1:
            raise ValueError("Unexpected pinned OpenAGC Prospero credential helper")
        start = source.index(start_marker)
        end = source.index(end_marker, start)
        function = source[start:end]
        if "kernel_set_ucred_authid" not in function or "kernel_get_proc" not in function:
            raise ValueError("Credential helper no longer matches the reviewed kernel path")
        function = (
            "/* " + GUARD + ": this package is a game app, not a payload. The payload SDK's\n"
            " * kernel helpers require payload_args_t initialized by its payload CRT.\n"
            " * Do not mutate process or thread credentials from the app. */\n"
            "#if !defined(OPENAGC_PROSPERO_APP)\n" + function + "\n#endif\n"
        )
        source = source[:start] + function + source[end:]

        call = (
            "    if (agcProsperoPrepareGpuCredentials() != AGC_OK)\n"
            "        return AGC_ERROR_NOT_INITIALIZED;"
        )
        if source.count(call) != 1:
            raise ValueError("Unexpected OpenAGC Prospero credential initialization")
        source = source.replace(
            call,
            "#if !defined(OPENAGC_PROSPERO_APP)\n"
            + call
            + "\n#else\n"
            + "    /* The title's launch credentials are authoritative. The /dev/gc open\n"
            + "     * below is the runtime capability check; failure stays on CPU ANVIL. */\n"
            + "#endif",
            1,
        )
        driver.write_text(source)
    elif source.count(GUARD) != 1:
        raise ValueError("Unexpected duplicate OpenAGC Prospero app credential guard")

    registry = root / "src/driver_registry.c"
    source = registry.read_text()
    if REGISTRY_GUARD not in source:
        start_marker = "int32_t agcDriverSelectFirmwareBackend(\n"
        end_marker = "\n#ifdef OPENAGC_PROSPERO\ntypedef struct AgcKernelSwVersion"
        if source.count(start_marker) != 1 or source.count(end_marker) != 1:
            raise ValueError("Unexpected pinned OpenAGC installed-driver selector")
        start = source.index(start_marker)
        end = source.index(end_marker, start)
        function = source[start:end]
        if "agcSonyDriverProfileForFirmware" not in function:
            raise ValueError("Installed-driver selector no longer checks Sony firmware profiles")
        source = (
            source[:start]
            + "/* " + REGISTRY_GUARD + ": game apps select the direct /dev/gc backend.\n"
            + " * The installed-Sony-driver selector belongs to payload/runtime builds. */\n"
            + "#if !defined(OPENAGC_PROSPERO_APP)\n"
            + function
            + "\n#endif\n"
            + source[end:]
        )
        registry.write_text(source)
    elif source.count(REGISTRY_GUARD) != 1:
        raise ValueError("Unexpected duplicate OpenAGC game-app selector guard")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("usage: prepare_openagc_game_app.py OPENAGC_SOURCE_ROOT")
    prepare(sys.argv[1])
