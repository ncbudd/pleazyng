#!/usr/bin/env python3
"""Keep explicitly approved historical Mac recovery on its universal recipe.

Run this adapter from a separate checkout pinned to the workflow SHA. The
product checkout stays at the approved frozen packaging SHA. Modern sources
cannot select this adapter by deleting a helper or a required runtime receipt.
"""
from __future__ import annotations

import argparse
import json
from pathlib import Path
import re
import subprocess
import sys

TOOLS_ROOT = Path(__file__).resolve().parents[2]
MODERN_MARKERS = ("scripts/apple/macos_architecture_packages.py",
                  "scripts/apple/sherpa-macos.lock.json",
                  "scripts/apple/whisper-macos-exports.lock.json")


def git(source: Path, *arguments: str, run=subprocess.run) -> str:
    return run(["git", "-C", str(source), *arguments], check=True,
               capture_output=True, text=True).stdout.strip()


def validate_context(source: Path, tools: Path, repair: str, product: str,
                     workflow: str, *, run=subprocess.run) -> dict:
    if (any(not re.fullmatch(r"[0-9a-f]{40}", value) for value in (repair, product, workflow))
            or len({repair, product, workflow}) != 3):
        raise ValueError("Legacy Mac delivery requires distinct exact product, repair and workflow SHAs")
    if (git(source, "rev-parse", "HEAD", run=run) != repair
            or git(tools, "rev-parse", "HEAD", run=run) != workflow):
        raise ValueError("Frozen Mac source and workflow tooling checkouts do not match their selected SHAs")
    # Inspect the committed tree as well as the working tree. Deleting modern
    # helpers/locks must never become an opt-out from their runtime checks.
    committed = git(source, "ls-tree", "--name-only", repair, "--", *MODERN_MARKERS, run=run)
    if committed or any((source / path).exists() or (source / path).is_symlink() for path in MODERN_MARKERS):
        raise ValueError("Modern Mac sources must use architecture packaging and their required native receipts")
    approval = tools / ".github/release-packaging-repairs.json"
    if approval.is_symlink() or not approval.is_file() or approval.stat().st_size > 1024 * 1024:
        raise ValueError("The workflow's frozen packaging approval catalog is unavailable")
    catalog = json.loads(approval.read_text())
    matches = [row for row in catalog.get("repairs", [])
               if row.get("product_source_sha") == product and row.get("packaging_source_sha") == repair]
    if catalog.get("schema_version") != 1 or len(matches) != 1:
        raise ValueError("The exact frozen Mac product/packaging pair is not approved")
    return {"schema_version": 1, "mode": "approved-frozen-universal",
            "product_source_sha": product, "packaging_source_sha": repair,
            "workflow_source_sha": workflow, "architectures": ["universal"],
            "current_size_policy_enforced": False}


def frozen_signing_recipe(source: Path) -> str:
    """Read only the historical literal shell step; never evaluate workflow YAML."""
    path = source / ".github/workflows/build.yml"
    if path.is_symlink() or not path.is_file():
        raise ValueError("The frozen Mac signing workflow is missing")
    lines = path.read_text().splitlines()
    jobs = [i for i, line in enumerate(lines) if line == "  build-macos:"]
    if len(jobs) != 1:
        raise ValueError("The frozen workflow does not have one Mac build job")
    start = jobs[0] + 1
    end = next((i for i in range(start, len(lines))
                if re.fullmatch(r"  [A-Za-z0-9_-]+:\s*", lines[i])), len(lines))
    matches = [i for i in range(start, end)
               if re.fullmatch(r"\s+- name: [\"']?Sign Application[\"']?\s*", lines[i])]
    if len(matches) != 1:
        raise ValueError("The frozen workflow does not have one original Sign Application step")
    start = matches[0] + 1
    step_indent = len(lines[matches[0]]) - len(lines[matches[0]].lstrip())
    end = next((i for i in range(start, end) if lines[i].startswith(" " * step_indent + "- ")), end)
    runs = [i for i in range(start, end) if re.fullmatch(r"\s+run: \|[+-]?\s*", lines[i])]
    if len(runs) != 1:
        raise ValueError("Historical Mac signing requires its original literal shell recipe")
    indent = len(lines[runs[0]]) - len(lines[runs[0]].lstrip()) + 2
    body = []
    for line in lines[runs[0] + 1:end]:
        if line.strip() and not line.startswith(" " * indent):
            break
        body.append(line[indent:] if line.strip() else "")
    script = "\n".join(body).strip() + "\n"
    for expression, variable in {
            "steps.macos-signing-identity.outputs.identity": "MACOS_SIGNING_IDENTITY",
            "secrets.APPLE_TEAM_ID": "APPLE_TEAM_ID"}.items():
        script = re.sub(r"\$\{\{\s*" + re.escape(expression) + r"\s*\}\}",
                        "${" + variable + ":?Required frozen signing value is missing}", script)
    if not script.strip() or "${{" in script:
        raise ValueError("The frozen signing recipe has an unsupported workflow expression")
    return script


def universal_app(workspace: Path) -> Path:
    root = workspace / "build/macos/Build/Products/Release"
    app = root / "Pleazyng.app"
    if app.is_symlink() or not app.is_dir():
        raise ValueError("Legacy recovery requires its original universal application")
    if (root / "architectures").exists() or (root / "architectures").is_symlink():
        raise ValueError("Legacy recovery cannot consume architecture-specific applications")
    if (app / "Contents/Resources/pleazyng-sherpa-runtime.json").exists():
        raise ValueError("A modern source-built runtime cannot use legacy delivery")
    return app


def deliver(operation: str, source: Path, tools: Path, workspace: Path,
            proof: dict, *, output: Path | None = None, run=subprocess.run) -> None:
    if operation == "check":
        return
    app = universal_app(workspace)
    if operation == "prepare":
        return  # Preserve the original universal bytes and all historical receipts.
    if operation == "sign":
        run(["bash", "-e", "-o", "pipefail", "-c", frozen_signing_recipe(source)],
            cwd=workspace, check=True)
    elif operation == "verify":
        run(["codesign", "--verify", "--deep", "--strict", "--all-architectures", str(app)], check=True)
    elif operation == "archive":
        destination = output or Path("notarization.zip")
        if not destination.is_absolute():
            destination = workspace / destination
        if destination.is_symlink():
            raise ValueError("The frozen notarization archive must not be a symlink")
        run(["ditto", "-c", "-k", "--keepParent", str(app), str(destination)], check=True)
    elif operation == "staple":
        run(["xcrun", "stapler", "staple", str(app)], check=True)
        run(["xcrun", "stapler", "validate", str(app)], check=True)
        run(["spctl", "--assess", "--type", "execute", "--verbose=4", str(app)], check=True)
    elif operation == "package":
        for arch in ("arm64", "x86_64"):
            if (workspace / f"pleazyng-macos-{arch}.dmg").exists():
                raise ValueError("Legacy recovery must not publish stale architecture-specific installers")
        script = source / "scripts/apple/create_release_dmg.sh"
        if script.is_symlink() or not script.is_file():
            raise ValueError("The original frozen Mac disk-image recipe is missing")
        run(["bash", str(script)], cwd=workspace, check=True)
        sys.path.insert(0, str(tools / "scripts/packaging"))
        from report_package_size import measure
        from release_sizes import measure_release
        dmg = workspace / "pleazyng-macos.dmg"
        report = measure(app, profile="macos-universal")
        images, violations = measure_release([dmg])
        reports = workspace / "build/symbols/macos"
        reports.mkdir(parents=True, exist_ok=True)
        (reports / "legacy-macos-delivery.json").write_text(json.dumps(
            {**proof, "app_size": report, "package_sizes": images,
             "violations": [*report["violations"], *violations]}, indent=2) + "\n")
        # External metadata only; the signed app and its provenance stay intact.
        (workspace / "macos-distribution.json").write_text(json.dumps(
            {"schema_version": 1, "architectures": ["universal"], "frozen_legacy": True}, indent=2) + "\n")
        (workspace / "macos-ed-signature.txt").write_text("\n")
        (workspace / "macos-dmg-size.txt").write_text(str(dmg.stat().st_size) + "\n")
    else:
        raise ValueError("Unsupported frozen Mac delivery operation")


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("operation", choices=("check", "prepare", "sign", "verify", "archive", "staple", "package"))
    parser.add_argument("--source-root", type=Path, required=True)
    parser.add_argument("--recovery-source-sha", required=True)
    parser.add_argument("--product-source-sha", required=True)
    parser.add_argument("--workflow-source-sha", required=True)
    parser.add_argument("--output", type=Path, default=Path("notarization.zip"))
    args = parser.parse_args()
    source = args.source_root.resolve(strict=True)
    proof = validate_context(source, TOOLS_ROOT, args.recovery_source_sha,
                             args.product_source_sha, args.workflow_source_sha)
    deliver(args.operation, source, TOOLS_ROOT, Path.cwd(), proof, output=args.output)


if __name__ == "__main__":
    main()
