"""Install the public-SDK-compatible OpenAGC VM operation mutex."""
from pathlib import Path
import shutil
import sys

HERE = Path(__file__).resolve().parent
INCLUDE = '#include "openagc/pleazyng_vm_operation_lock.h"'


def install(openagc_root):
    root = Path(openagc_root)
    source = root / "src"
    include = root / "include/openagc"
    if not (source / "runtime.c").is_file():
        raise ValueError("OpenAGC source tree is missing runtime.c")

    for name in ("memory.c", "driver_prospero.c"):
        path = source / name
        text = path.read_text(encoding="utf-8")
        include_count = text.count(INCLUDE)
        if include_count == 1:
            continue
        if include_count:
            raise ValueError(f"Unsupported OpenAGC {name}: duplicate compatibility include")
        anchor = "#include <ps5/kernel.h>"
        if text.count(anchor) != 1:
            raise ValueError(f"Unsupported OpenAGC {name}: expected one PS5 kernel include")
        path.write_text(text.replace(anchor, anchor + "\n" + INCLUDE, 1), encoding="utf-8")

    include.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(HERE / "openagc_vm_operation_lock.h", include / "pleazyng_vm_operation_lock.h")
    shutil.copyfile(HERE / "openagc_vm_operation_lock.c", source / "pleazyng_vm_operation_lock.c")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        raise SystemExit("Usage: install_openagc_vm_lock.py OPENAGC_SOURCE_ROOT")
    install(sys.argv[1])
