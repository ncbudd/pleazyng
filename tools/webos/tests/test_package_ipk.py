from __future__ import annotations

import io
import hashlib
import json
import os
import sys
import tarfile
import tempfile
import unittest
from pathlib import Path


TOOLS_ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(TOOLS_ROOT))

import package_ipk  # noqa: E402
import verify_package  # noqa: E402


APP_ID = "org.snapetech.pleazyng"


def make_elf32_arm() -> bytes:
    header = bytearray(64)
    header[:4] = b"\x7fELF"
    header[4] = 1  # ELFCLASS32
    header[5] = 1  # little-endian
    header[6] = 1  # current ELF version
    header[18:20] = (40).to_bytes(2, "little")  # EM_ARM
    return bytes(header)


def make_staging_tree(root: Path) -> tuple[Path, Path]:
    output = root / "ipk"
    app = output / "data/usr/palm/applications" / APP_ID
    (app / "appdata").mkdir(parents=True)
    (app / "appinfo.json").write_text(
        json.dumps({"id": APP_ID, "version": "2.24.1", "type": "native", "main": "pleazyng"}),
        encoding="utf-8",
    )
    executable = app / "pleazyng"
    executable.write_bytes(make_elf32_arm())
    executable.chmod(0o755)
    (app / "icon.png").write_bytes(b"icon")
    return output, app


class PackageIpkTests(unittest.TestCase):
    def test_tv_player_prunes_only_unused_desktop_model_and_manifest_entry(self):
        from native_flutter_assets import codec
        from optimize_runtime import DESKTOP_GRAPH, optimize

        tv = "lib/libpleazyng_tv_mpv.so"
        for marker in (None, tv, "lib/libonnxruntime.so.1", "providers.linux.tsv", "lib/libplezy_motion_engine.so"):
            with self.subTest(marker=marker), tempfile.TemporaryDirectory() as temporary:
                _, app = make_staging_tree(Path(temporary))
                (app / "lib").mkdir()
                if marker:
                    (app / tv).touch()
                    (app / marker).touch()
                assets = app / "data/flutter_assets"
                retained = "assets/motion_models/tv-provider.onnx"
                paths = (DESKTOP_GRAPH, retained, "assets/licenses/ANVIL_MIT_LICENSE.txt")
                for name in paths:
                    (assets / name).parent.mkdir(parents=True, exist_ok=True)
                    (assets / name).write_bytes(b"preserved bytes")
                manifest = assets / "AssetManifest.bin"
                manifest.write_bytes(codec.encode_manifest({key: [{"asset": key}] for key in paths}))
                report = optimize(app)
                expected = set(paths) - ({DESKTOP_GRAPH} if marker == tv else set())
                self.assertEqual(set(codec.decode_manifest(manifest.read_bytes())), expected)
                self.assertEqual({key for key in paths if (assets / key).exists()}, expected)
                self.assertEqual(report["flutterAssets"]["removed"], sorted(set(paths) - expected))
                self.assertEqual(optimize(app)["flutterAssets"]["savedBytes"], 0)

    def test_build_inputs_are_removed_but_corresponding_sources_stay_bundled(self) -> None:
        with tempfile.TemporaryDirectory(dir=os.environ["PLEZY_WEBOS_TEST_TMP"]) as temporary:
            output, app = make_staging_tree(Path(temporary))
            paths = {"lib/libtorrent-rasterbar.a": b"unused archive",
                     "include/libtorrent/session.hpp": b"unused SDK header",
                     "lib/cmake/LibtorrentRasterbar/config.cmake": b"unused SDK config",
                     "lib/romm-notices/host/include/miniaudio.h": b"corresponding source",
                     "share/plezy/licenses/libtorrent.txt": b"license"}
            for relative, contents in paths.items():
                destination = app / relative
                destination.parent.mkdir(parents=True, exist_ok=True)
                destination.write_bytes(contents)
            artifact = package_ipk.package(app, output)
            with tarfile.open(fileobj=io.BytesIO(verify_package.read_ar_archive(artifact)["data.tar.gz"]), mode="r:gz") as archive:
                names = set(archive.getnames())
            prefix = str(verify_package.APP_ROOT) + "/"
            for relative in list(paths)[:3]:
                self.assertNotIn(prefix + relative, names)
            for relative in list(paths)[3:]:
                self.assertIn(prefix + relative, names)
            report = json.loads((output / "webos-runtime-size.json").read_text())
            self.assertLess(report["afterBytes"], report["beforeBytes"])
            self.assertFalse(report["physicalDeviceQualified"])

    def test_ipk_verifier_rejects_build_only_runtime_entries(self) -> None:
        for name in ("lib/libtorrent-rasterbar.a", "lib/pkgconfig/libtorrent.pc", "include/libtorrent/version.hpp"):
            with self.subTest(name=name):
                output = io.BytesIO()
                with tarfile.open(fileobj=output, mode="w:gz") as archive:
                    row = tarfile.TarInfo(str(verify_package.APP_ROOT / name))
                    row.size, row.mode = 1, 0o644
                    archive.addfile(row, io.BytesIO(b"x"))
                with self.assertRaisesRegex(ValueError, "build-only"):
                    verify_package.read_tar_members(output.getvalue(), set())

    def test_regular_webos_ipk_validation_requires_visualizer_runtime(self) -> None:
        with self.assertRaisesRegex(ValueError, "omits the required MilkRust runtime"):
            verify_package.inspect_visualizer({})

    def test_milkrust_provenance_accepts_private_pleazyng_build_run(self) -> None:
        manifest = {
            "schemaVersion": 2,
            "renderProtocol": 2,
            "hostSourceRevision": "a" * 40,
            "abi": 2,
            "target": "webos-arm",
            "sourceRevision": json.loads(
                (TOOLS_ROOT.parents[1] / "native/visualizer/sources.lock.json").read_text(encoding="utf-8")
            )["milkrust"]["commit"],
            "runnerPolicy": "private-ephemeral-jit",
            "buildRun": "https://github.com/snapetech-org/pleazyng/actions/runs/123",
            "librarySha256": "0" * 64,
            "sourceArchiveSha256": "1" * 64,
            "noticesSha256": "2" * 64,
            "helperSha256": "3" * 64,
            "hostSourceArchiveSha256": "4" * 64,
        }
        for repository in ("pleazyng", "PlezyNG", "MilkRust"):
            manifest["buildRun"] = f"https://github.com/snapetech-org/{repository}/actions/runs/123"
            package_ipk._validate_visualizer_manifest(json.dumps(manifest).encode("utf-8"))
        for url in ("https://github.com/another-org/pleazyng/actions/runs/123",
                    "https://github.com/snapetech-org/unreviewed/actions/runs/123",
                    "https://github.com/snapetech-org/pleazyng/actions/runs/123/extra"):
            manifest["buildRun"] = url
            with self.subTest(url=url), self.assertRaises(package_ipk.PackageError):
                package_ipk._validate_visualizer_manifest(json.dumps(manifest).encode("utf-8"))

    def test_helper_bundle_is_verified_and_staged_executable(self) -> None:
        with tempfile.TemporaryDirectory(dir=os.environ["PLEZY_WEBOS_TEST_TMP"]) as temporary:
            root = Path(temporary)
            _, app = make_staging_tree(root)
            (app / "lib").mkdir()
            bundle = root / "renderer"
            bundle.mkdir()
            content = {name: make_elf32_arm() if name.endswith(".so") or name == "plezy_visualizer_helper" else b"source/notices fixture"
                       for name in package_ipk.VISUALIZER_FILES}
            manifest = {
                "schemaVersion": 2, "renderProtocol": 2, "hostSourceRevision": "a" * 40,
                "abi": 2, "target": "webos-arm", "runnerPolicy": "private-ephemeral-jit",
                "sourceRevision": json.loads((package_ipk.ROOT / "native/visualizer/sources.lock.json").read_text())["milkrust"]["commit"],
                "buildRun": "https://github.com/snapetech-org/pleazyng/actions/runs/123",
            }
            for name, data in content.items():
                (bundle / name).write_bytes(data)
                manifest[package_ipk.VISUALIZER_FILES[name][0]] = hashlib.sha256(data).hexdigest()
            raw = json.dumps(manifest).encode()
            (bundle / "milkrust-native.json").write_bytes(raw)
            reviewed = hashlib.sha256(raw).hexdigest()
            (bundle / "plezy_visualizer_helper").unlink()
            with self.assertRaisesRegex(package_ipk.PackageError, "complete reviewed bundle"):
                package_ipk._stage_visualizer(app, bundle, reviewed)
            (bundle / "plezy_visualizer_helper").write_bytes(b"altered")
            with self.assertRaisesRegex(package_ipk.PackageError, "digest mismatch"):
                package_ipk._stage_visualizer(app, bundle, reviewed)
            (bundle / "plezy_visualizer_helper").write_bytes(content["plezy_visualizer_helper"])
            package_ipk._stage_visualizer(app, bundle, reviewed)
            self.assertEqual((app / "lib/plezy_visualizer_helper").stat().st_mode & 0o777, 0o755)
            self.assertEqual((app / "visualizer/visualizer-host-source.tar.gz").read_bytes(), content["visualizer-host-source.tar.gz"])
            entries = {str(verify_package.APP_ROOT / "visualizer/milkrust-native.json"): raw}
            for name, data in content.items():
                folder = "lib" if name.endswith(".so") or name == "plezy_visualizer_helper" else "visualizer"
                entries[str(verify_package.APP_ROOT / folder / name)] = data
            self.assertFalse(verify_package.inspect_visualizer(entries)["hardwareQualified"])
            for name in entries:
                with self.subTest(missing=name), self.assertRaisesRegex(ValueError, "incomplete"):
                    verify_package.inspect_visualizer({key: value for key, value in entries.items() if key != name})

    def test_control_parser_rejects_duplicate_fields(self) -> None:
        with self.assertRaisesRegex(ValueError, "repeats field 'Package'"):
            verify_package.parse_control_fields(b"Package: first\nPackage: second\n\n")

    def test_billing_profile_requires_fixed_paid_configuration(self) -> None:
        tester = package_ipk.paymentwall_build_profile("tester")
        self.assertEqual(verify_package.inspect_paymentwall_build(json.dumps(tester).encode()), tester)
        with self.assertRaisesRegex(package_ipk.PackageError, "tester IPKs cannot contain"):
            package_ipk.paymentwall_build_profile("tester", api_origin="https://billing.pleazyng.app")
        with self.assertRaisesRegex(package_ipk.PackageError, "fixed billing origin"):
            package_ipk.paymentwall_build_profile("paid", api_origin="https://evil.invalid", public_key_sha256="a" * 64)
        with self.assertRaisesRegex(ValueError, "unexpected or inconsistent"):
            verify_package.inspect_paymentwall_build(
                json.dumps({**tester, "supporterMode": "iap"}).encode()
            )

    def test_paid_billing_profile_records_only_public_key_fingerprint(self) -> None:
        profile = package_ipk.paymentwall_build_profile(
            "paid",
            api_origin="https://billing.pleazyng.app",
            public_key_sha256="a" * 64,
        )
        verified = verify_package.inspect_paymentwall_build(json.dumps(profile).encode())
        self.assertEqual(verified["billingMode"], "paid")
        self.assertEqual(verified["supporterMode"], "iap")
        self.assertEqual(verified["paymentwall"]["grantPublicKeySha256"], "a" * 64)
        self.assertNotIn('"grantPublicKey":', json.dumps(profile))

    def test_ipk_verifier_rejects_symlink_input(self) -> None:
        with tempfile.TemporaryDirectory(dir=os.environ["PLEZY_WEBOS_TEST_TMP"]) as temporary:
            root = Path(temporary)
            target = root / "valid.ipk"
            target.write_bytes(b"not an IPK")
            link = root / "linked.ipk"
            link.symlink_to(target)
            with self.assertRaisesRegex(ValueError, "regular, non-symlink file"):
                verify_package.read_ar_archive(link)

    def test_package_is_deterministic_and_has_restricted_paths(self) -> None:
        with tempfile.TemporaryDirectory(dir=os.environ["PLEZY_WEBOS_TEST_TMP"]) as temporary:
            output, app = make_staging_tree(Path(temporary))
            first = package_ipk.package(app, output)
            first_bytes = first.read_bytes()
            second = package_ipk.package(app, output)
            self.assertEqual(first_bytes, second.read_bytes())

            ar_members = verify_package.read_ar_archive(first)
            self.assertEqual(list(ar_members), ["debian-binary", "control.tar.gz", "data.tar.gz"])
            control = verify_package.read_tar_member(ar_members["control.tar.gz"], "control").decode("utf-8")
            control_fields = {
                key.strip(): value.strip()
                for line in control.splitlines()
                if ":" in line
                for key, value in [line.split(":", 1)]
            }
            self.assertEqual(control_fields["Maintainer"], "SnapeTech <noreply@github.com>")
            self.assertEqual(control_fields["Description"], "Play movies, shows and music from Plex, Jellyfin or Emby on LG webOS TVs.")
            self.assertNotIn("nobody@example.com", control)
            self.assertNotIn("This is a webOS application.", control)
            data_files = verify_package.read_tar_members(
                ar_members["data.tar.gz"],
                {f"usr/palm/applications/{APP_ID}/pleazyng"},
            )
            self.assertEqual(data_files[f"usr/palm/applications/{APP_ID}/pleazyng"], make_elf32_arm())

            with tarfile.open(fileobj=io.BytesIO(ar_members["data.tar.gz"]), mode="r:gz") as archive:
                appdata = archive.getmember(f"usr/palm/applications/{APP_ID}/appdata")
                executable = archive.getmember(f"usr/palm/applications/{APP_ID}/pleazyng")
                self.assertEqual(appdata.mode, 0o777)
                self.assertEqual(executable.mode, 0o755)

    def test_package_rejects_symlinks(self) -> None:
        with tempfile.TemporaryDirectory(dir=os.environ["PLEZY_WEBOS_TEST_TMP"]) as temporary:
            output, app = make_staging_tree(Path(temporary))
            external = Path(temporary) / "external-secret"
            external.write_text("must not be packaged", encoding="utf-8")
            (app / "link-out").symlink_to(external)
            with self.assertRaisesRegex(package_ipk.PackageError, "symbolic links are forbidden"):
                package_ipk.package(app, output)

    def test_verifier_rejects_tar_path_traversal(self) -> None:
        contents = io.BytesIO()
        with tarfile.open(fileobj=contents, mode="w", format=tarfile.USTAR_FORMAT) as archive:
            member = tarfile.TarInfo("../outside")
            member.size = 0
            archive.addfile(member, io.BytesIO())
        compressed = io.BytesIO()
        import gzip

        with gzip.GzipFile(fileobj=compressed, mode="wb", mtime=0) as output:
            output.write(contents.getvalue())
        with self.assertRaisesRegex(ValueError, "unsafe path"):
            verify_package.read_tar_members(compressed.getvalue(), {"../outside"})


if __name__ == "__main__":
    unittest.main()
