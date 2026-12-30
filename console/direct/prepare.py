"""Resolve the same native clients as desktop, without optional Pyrowave/Vulkan."""
from pathlib import Path
import json
import shutil
import os
import stat
import sys

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "scripts/games"))
from prepare_steam import checkout, apply_patches


def clear_readonly(function, name, error):
    if not isinstance(error[1], PermissionError):
        raise error[1]
    os.chmod(name, stat.S_IWRITE | stat.S_IREAD)
    function(name)


def prepare(out):
    lock = json.loads((ROOT / "games-native.lock.json").read_text())
    sources = {f"steam/{k}": v for k, v in lock["steamRuntime"].items() if k != "pyrowave"}
    sources["moonlight-common"] = {
        "repository": "https://github.com/moonlight-stream/moonlight-common-c.git",
        "revision": lock["moonlightAndroid"]["commonRevision"],
    }
    sources["tinyxml2"] = {"repository": "https://github.com/leethomason/tinyxml2.git",
                            "revision": "9148bdf719e997d1f474be6bcc7943881046dba1"}
    out.mkdir(parents=True, exist_ok=False)
    (out / "steam").mkdir()
    for folder, spec in sources.items():
        checkout(out / folder, spec)
    patches = ROOT / "scripts/games/patches"
    for lib, prefix in (("ihslib", "steam-runtime-"), ("opus", "steam-opus-")):
        changes = sorted(patches.glob(prefix + "*.patch"))
        if not changes:
            raise ValueError("Missing native integration patches")
        apply_patches(out / "steam" / lib, changes)
    for library in ("steam", "moonlight-common"):
        (out / library / ".plezy-recipe").write_text("console")
    notices = out / "notices"
    notices.mkdir()
    (notices / "sources.json").write_text(json.dumps(sources, indent=2))
    for path in list(out.rglob(".git")):
        if path.is_dir():
            shutil.rmtree(path, onerror=clear_readonly)
        elif path.is_file():
            path.unlink()
    for folder in sources:
        for file in (out / folder).rglob("*"):
            if file.is_file() and file.name.lower().startswith(("license", "copying", "notice")):
                shutil.copyfile(file, notices / ("-".join(file.relative_to(out).parts) + ".txt"))


if __name__ == "__main__":
    prepare(Path(sys.argv[1]))
