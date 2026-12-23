"""Apply the native Pleazyng frontend to a fresh, pinned PS5 player worktree."""
import argparse
import json
from pathlib import Path
import re
import shutil
import subprocess

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
LOCK = json.loads((HERE / "lock.json").read_text())
TITLE = LOCK["title"]


def content_version(version):
    if not re.fullmatch(r"(?:0|[1-9]\d?)\.(?:0|[1-9]\d{0,2})\.(?:0|[1-9]\d{0,2})", version):
        raise ValueError(f"PS5 contentVersion cannot represent {version!r}")
    major, minor, patch = map(int, version.split("."))
    return f"{major:02d}.{minor:03d}.{patch:03d}"


def identity(params, version):
    if params["titleId"] != "PPSA99039" or params["applicationDrmType"] != "free":
        raise ValueError("Unexpected upstream application identity")
    params.update(titleId=TITLE, conceptId=TITLE[4:], contentId=f"UP9000-{TITLE}_00-PLEAZYNG00000000",
                  contentVersion=content_version(version), masterVersion="01.00")
    for entry in params["localizedParameters"].values():
        if isinstance(entry, dict):
            entry["titleName"] = "Pleazyng"
    return params


def artwork(app):
    # Package the same approved artwork used by the Linux and TV clients.
    tool = shutil.which("magick") or shutil.which("convert")
    if not tool:
        raise RuntimeError("ImageMagick is required")
    icon = ROOT / "assets/pleazyng.png"
    wordmark = ROOT / "assets/branding/pleazyng-wordmark-dark.png"
    for size, target in [(512, "sce_sys/icon0.png"), (128, "assets/icons/icon_logo.png")]:
        (app / target).parent.mkdir(exist_ok=True, parents=True)
        subprocess.run([tool, icon, "-resize", f"{size}x{size}", "-strip", "PNG32:" + str(app / target)], check=True)
    for name in ["pic0.png", "pic1.png"]:
        subprocess.run([tool, wordmark, "-resize", "960x240", "-gravity", "center",
                        "-background", "#071527", "-extent", "1920x1080", "-alpha", "remove",
                        "-strip", "PNG24:" + str(app / "sce_sys" / name)], check=True)


def adapt(tree, version):
    app = tree / "projects/evoplayer"
    if (app / "VERSION").read_text().strip().lstrip("v") != LOCK["release"]:
        raise ValueError("Unexpected PS5 player version")
    param = app / "sce_sys/param.json"
    params = identity(json.loads(param.read_text()), version)
    subprocess.run(["git", "apply", "--check", HERE / "player.patch"], cwd=tree, check=True)
    subprocess.run(["git", "apply", HERE / "player.patch"], cwd=tree, check=True)
    shutil.copyfile(HERE / "home.hpp", app / "include/pleazyng_home.hpp")
    param.write_text(json.dumps(params, indent=2) + "\n")
    (app / "VERSION").write_text(version + "\n")
    # Preserve the embedded provider URI scheme, C ABI and all upstream credits.
    renames = {
        "/data/evoplayer": "/data/pleazyng", "/download0/evoplayer": "/download0/pleazyng",
        "PPSA99039": TITLE, "EVO PLAYER PRO": "PLEAZYNG", "EVO PLAYER": "PLEAZYNG",
        "EVO Player Pro": "Pleazyng", "EVO Player": "Pleazyng",
        "EVOPlayer-PS5": "Pleazyng-PS5", "evo-ps5": "plz-ps5",
        "EVO CLOSED UNEXPECTEDLY": "PLEAZYNG CLOSED UNEXPECTEDLY",
        "EVO crashed?": "Pleazyng closed?", "and EVO plays": "and Pleazyng plays",
        "v0.11.0</": f"v{version}</",
    }
    for path in app.rglob("*"):
        if path.suffix not in {".c", ".cpp", ".h", ".hpp", ".rml", ".rcss"} or path.is_symlink():
            continue
        if path.name == "evo_changelog.h":
            continue
        raw = path.read_bytes()
        updated = raw
        for old, new in renames.items():
            updated = updated.replace(old.encode(), new.encode())
        updated = updated.replace(b"Based on Pleazyng by sainsaji", b"Based on EVO Player by sainsaji")
        if path.suffix == ".rcss":
            updated = updated.replace(b"#06090e", b"#071527").replace(b"#ffcd00", b"#56d6ce")
        if raw != updated:
            path.write_bytes(updated)
    # Make the on-device history distinguish our version from engine history.
    history = app / "include/evo_changelog.h"
    start = "static const evo_changelog_release EVO_CHANGELOG_RELEASES[] = {"
    before, after = history.read_text().split(start)
    history.write_text(before + '''static const evo_changelog_item PLEAZYNG_CHANGES[] = {
    { EVO_CL_NEW, "OPEN PLEX, JELLYFIN, EMBY, M3U AND XTREAM FROM HOME" },
    { EVO_CL_NEW, "TRIANGLE SWITCHES BETWEEN SOURCES AND LIBRARY" },
    { EVO_CL_VERSION, "BASED ON EVO PLAYER 0.14.5. OLDER ENTRIES DESCRIBE THE ENGINE." }
};

''' + start + '\n    { "' + version + '", "PLEAZYNG FOR PS5", "PLEAZYNG", PLEAZYNG_CHANGES, 3 },' + after)
    notices = app / "assets/licenses/pleazyng"
    notices.mkdir(parents=True, exist_ok=True)
    for source, name in [(HERE / "NOTICE", "NOTICE"), (ROOT / "LICENSE", "GPL-3.0"),
                         (app / "NOTICE", "EVO-NOTICE"), (tree / "COPYRIGHT.md", "EVO-COPYRIGHT.md"),
                         (HERE / "lock.json", "components.json")]:
        shutil.copyfile(source, notices / name)
    for source in (tree / "third_party/ps5-homebrew-ui").glob("LICENSE*"):
        if source.is_file():
            shutil.copyfile(source, notices / ("UI-" + source.name))
    artwork(app)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("tree", type=Path)
    parser.add_argument("version")
    args = parser.parse_args()
    for path, rev in [(args.tree, LOCK["revision"]), (args.tree / "third_party/ps5-homebrew-ui", LOCK["ui_revision"])]:
        actual = subprocess.check_output(["git", "-C", path, "rev-parse", "HEAD"], text=True).strip()
        if actual != rev or subprocess.check_output(["git", "-C", path, "status", "--porcelain"]):
            raise SystemExit(f"Expected clean {path} at {rev}")
    adapt(args.tree, args.version)
