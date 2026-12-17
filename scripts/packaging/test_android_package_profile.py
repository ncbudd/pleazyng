#!/usr/bin/env python3
"""Qualify native Android profile boundaries without an Android SDK."""
from __future__ import annotations

import importlib.util
import hashlib
import lzma
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest import mock
import zipfile

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location("android_package_profile", HERE / "android_package_profile.py")
module = importlib.util.module_from_spec(spec)
spec.loader.exec_module(module)


def registration(name, klass):
    return (
        "    try {\n"
        f"      flutterEngine.getPlugins().add(new {klass}());\n"
        "    } catch (Exception e) {\n"
        f'      Log.e(TAG, "Error registering plugin {name}, {klass}", e);\n'
        "    }\n"
    )


def registrant():
    return ("package io.flutter.plugins;\npublic final class GeneratedPluginRegistrant {\n"
            "  public static void registerWith(FlutterEngine flutterEngine) {\n"
            + registration("flutter_whisper_ggml", "org.whisper.WhisperPlugin")
            + registration("os_media_controls", "com.plezy.MediaControlsPlugin")
            + registration("background_downloader", "com.download.DownloadPlugin")
            + registration("flutter_secure_storage", "com.secure.StoragePlugin")
            + registration("google_sign_in_android", "com.google.SignInPlugin")
            + registration("flutter_chrome_cast", "com.cast.CastPlugin")
            + registration("plezy_torrent", "org.plezy.TorrentPlugin")
            + "  }\n}\n")


class ProfileTest(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)

    def assets(self):
        source = self.root / "input"
        flutter = source / "flutter_assets"
        files = [
            "assets/reader/index.html", "assets/shaders/packed/video.xz",
            "assets/visualizer/preset.rmpack", "assets/chapter_marker_model.bin",
            "assets/fonts/packed/subtitles.xz", "assets/images/music.png",
            "packages/pdfrx/pdfium.wasm", "packages/flutter_whisper_ggml/assets/whisper.js",
        ]
        # Use the actual browser asset list rather than pretending a native
        # inference file is disposable.
        files.extend(module.assets_module.codec.WEB_ASSETS)
        for name in files:
            target = flutter / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(b"test asset")
        manifest = {name: [{"asset": name}] for name in set(files)}
        (flutter / "AssetManifest.bin").write_bytes(module.assets_module.codec.encode_manifest(manifest))
        (flutter / "AssetManifest.json").write_text(json.dumps({key: [key] for key in manifest}))
        (source / "audio-license.txt").write_text("retained license")
        return source

    def test_samsung_assets_round_trip_with_bounded_existing_decoder_contract(self):
        source = self.assets()
        folder = Path("litert/samsung/litecore/lib/arm64-v8a")
        original = source / folder / "libgraphgen.so"
        original.parent.mkdir(parents=True)
        data = b"verified offline payload" * 15000
        original.write_bytes(data)
        neighbor = original.with_name("libsmall.so")
        neighbor.write_bytes(b"small")
        sums = source / "litert/samsung/SHA256SUMS"
        sums.write_text(hashlib.sha256(data).hexdigest() + "  ./litecore/lib/arm64-v8a/libgraphgen.so\n")
        out = self.root / "output"
        report = module.stage_assets(source, out, automotive=False)
        self.assertGreater(report["liteCoreSavedBytes"], 0)
        self.assertEqual(original.read_bytes(), data)
        self.assertFalse((out / folder / original.name).exists())
        self.assertEqual((out / folder / neighbor.name).read_bytes(), b"small")
        pack = (out / folder / "libgraphgen.so.xz").read_bytes()
        metadata = json.loads((out / folder / "packed.json").read_text())[original.name]
        self.assertEqual(metadata, {"bytes": len(data), "packedBytes": len(pack),
                                    "sha256": hashlib.sha256(pack).hexdigest()})
        self.assertEqual(lzma.decompress(pack, memlimit=17 * 1024**2), data)
        sums.write_text("0" * 64 + "  litecore/lib/arm64-v8a/libgraphgen.so\n")
        with self.assertRaisesRegex(ValueError, "checksum"):
            module.stage_assets(source, out, automotive=False)
        self.assertEqual((out / folder / "libgraphgen.so.xz").read_bytes(), pack)

    def test_full_profile_retains_native_features_and_input(self):
        source = self.assets()
        output = self.root / "output"
        report = module.stage_assets(source, output, automotive=False)
        self.assertEqual(report["profile"], "full")
        for relative in ["assets/reader/index.html", "assets/visualizer/preset.rmpack", "assets/fonts/packed/subtitles.xz"]:
            self.assertTrue((output / "flutter_assets" / relative).is_file())
        for relative in module.assets_module.codec.WEB_ASSETS:
            self.assertFalse((output / "flutter_assets" / relative).exists())
            self.assertTrue((source / "flutter_assets" / relative).is_file())
        self.assertTrue((output / "audio-license.txt").is_file())

    def test_automotive_removes_only_declared_assets_and_repairs_manifests(self):
        output = self.root / "output"
        report = module.stage_assets(self.assets(), output, automotive=True)
        self.assertEqual(report["profile"], "automotive-music")
        flutter = output / "flutter_assets"
        for relative in ["assets/reader/index.html", "assets/visualizer/preset.rmpack"]:
            self.assertFalse((flutter / relative).exists())
        # Audio metadata also uses the chapter classifier. Keep that shared
        # consumer even though the full video screen is absent.
        self.assertTrue((flutter / "assets/chapter_marker_model.bin").is_file())
        self.assertTrue((flutter / "assets/fonts/packed/subtitles.xz").is_file())
        binary = module.assets_module.codec.decode_manifest((flutter / "AssetManifest.bin").read_bytes())
        legacy = json.loads((flutter / "AssetManifest.json").read_text())
        self.assertEqual(set(binary), set(legacy))
        self.assertEqual(set(binary), {
            "assets/fonts/packed/subtitles.xz", "assets/images/music.png",
            "assets/chapter_marker_model.bin",
            "packages/flutter_whisper_ggml/assets/whisper.js",
        } - set(module.assets_module.codec.WEB_ASSETS))

    def test_stale_profile_output_is_replaced(self):
        source = self.assets()
        output = self.root / "output"
        module.stage_assets(source, output, automotive=False)
        module.stage_assets(source, output, automotive=True)
        self.assertFalse((output / "flutter_assets/assets/reader/index.html").exists())
        module.stage_assets(source, output, automotive=False)
        self.assertTrue((output / "flutter_assets/assets/reader/index.html").is_file())

    def test_failed_promotion_restores_previous_output(self):
        source, output = self.assets(), self.root / "output"
        module.stage_assets(source, output, automotive=False)
        original_replace = os.replace

        def fail_candidate(candidate, destination):
            if Path(candidate).name == "assets" and Path(destination) == output:
                raise OSError("simulated interrupted promotion")
            return original_replace(candidate, destination)

        with mock.patch.object(module.os, "replace", side_effect=fail_candidate):
            with self.assertRaisesRegex(OSError, "interrupted promotion"):
                module.stage_assets(source, output, automotive=True)
        self.assertTrue((output / "flutter_assets/assets/reader/index.html").is_file())
        self.assertEqual((output / "audio-license.txt").read_text(), "retained license")

    def test_invalid_manifest_and_links_leave_previous_output_untouched(self):
        source = self.assets()
        output = self.root / "output"
        output.mkdir()
        (output / "previous").write_text("keep")
        (source / "flutter_assets/AssetManifest.bin").write_bytes(b"broken")
        with self.assertRaises((ValueError, RuntimeError)):
            module.stage_assets(source, output, automotive=True)
        self.assertEqual((output / "previous").read_text(), "keep")
        (source / "linked").symlink_to(output)
        with self.assertRaisesRegex(ValueError, "links"):
            module.stage_assets(source, output, automotive=True)
        with self.assertRaisesRegex(ValueError, "separate"):
            module.stage_assets(source, source / "nested", automotive=True)

    def test_missing_flutter_is_allowed_only_for_explicit_native_validation(self):
        source, output = self.root / "native", self.root / "output"
        source.mkdir()
        (source / "native-fixture").write_text("keep native instrumentation input")
        for automotive in (False, True):
            with self.assertRaisesRegex(ValueError, "complete Flutter"):
                module.stage_assets(source, output, automotive=automotive)
        result = module.stage_assets(source, output, automotive=False, native_validation=True)
        self.assertTrue(result["nativeValidationWithoutFlutter"])
        self.assertEqual((output / "native-fixture").read_text(), "keep native instrumentation input")
        self.assertFalse((output / "flutter_assets").exists())
        (source / "flutter_assets").mkdir()
        with self.assertRaisesRegex(ValueError, "complete Flutter"):
            module.stage_assets(source, output, automotive=False)
        self.assertTrue((output / "native-fixture").is_file())

    def test_registrant_retains_audio_auth_download_and_cast(self):
        original = registrant()
        filtered, removed = module.filter_registrant(original, set(module.profile()["excludedPlugins"]))
        self.assertEqual(removed, ["flutter_whisper_ggml"])
        self.assertNotIn("WhisperPlugin", filtered)
        for name in ["MediaControlsPlugin", "DownloadPlugin", "StoragePlugin", "SignInPlugin", "CastPlugin", "TorrentPlugin"]:
            self.assertIn(name, filtered)
        source, output = self.root / "original.java", self.root / "generated/GeneratedPluginRegistrant.java"
        source.write_text(original)
        module.write_registrant(source, output)
        self.assertEqual(source.read_text(), original)
        self.assertEqual(output.read_text(), filtered)

    def test_unknown_registrant_template_fails_closed(self):
        changed = registrant().replace("catch (Exception e)", "catch (Throwable e)")
        with self.assertRaisesRegex(ValueError, "template changed"):
            module.filter_registrant(changed, set(module.profile()["excludedPlugins"]))
        duplicate = registrant().replace("  }\n}\n", registration("os_media_controls", "com.plezy.MediaControlsPlugin") + "  }\n}\n")
        with self.assertRaisesRegex(ValueError, "Duplicate"):
            module.filter_registrant(duplicate, set())

    def test_automotive_wrapper_pairs_native_and_dart_profiles(self):
        fake_bin = self.root / "bin"
        fake_bin.mkdir()
        flutter = fake_bin / "flutter"
        flutter.write_text('#!/bin/sh\nprintf "%s\\n" "$ORG_GRADLE_PROJECT_pleazyngAutomotiveMedia" "$@"\n')
        flutter.chmod(0o755)
        env = dict(os.environ, PATH=f"{fake_bin}:{os.environ['PATH']}")
        wrapper = module.ROOT / "scripts/build_automotive_music.sh"
        result = subprocess.run(["bash", str(wrapper), "--release", "--target-platform", "android-arm64"],
                                env=env, check=True, text=True, capture_output=True)
        arguments = result.stdout.splitlines()
        self.assertEqual(arguments[0], "true")
        self.assertIn("lib/main_automotive.dart", arguments)
        self.assertIn("--dart-define=PLEAZYNG_AUTOMOTIVE_MEDIA=true", arguments)
        for override in [["--target", "lib/main.dart"], ["-tlib/main.dart"],
                         ["--dart-define=PLEAZYNG_AUTOMOTIVE_MEDIA=false"],
                         ["--dart-define", "PLEAZYNG_AUTOMOTIVE_MEDIA=false"]]:
            rejected = subprocess.run(["bash", str(wrapper), *override], env=env, text=True, capture_output=True)
            self.assertEqual(rejected.returncode, 2)

    @staticmethod
    def audio_payload(prefix="", abis=("arm64-v8a",)):
        return [f"{prefix}lib/{abi}/{library}" for abi in abis for library in (
            "libmpv.so", "libplayer.so", "libavcodec.so", "libavformat.so", "libavutil.so",
            "libswresample.so", "libffmpegJNI.so",
        )]

    def test_final_apk_and_aab_keep_audio_for_every_shipped_abi(self):
        for prefix, abis in [("", ("arm64-v8a",)), ("base/", ("arm64-v8a", "armeabi-v7a", "x86_64"))]:
            names = self.audio_payload(prefix, abis)
            names.extend([
                f"{prefix}assets/flutter_assets/assets/chapter_marker_model.bin",
                f"{prefix}assets/flutter_assets/assets/fonts/packed/subtitles.xz",
                f"{prefix}lib/arm64-v8a/libplezy_torrent.so",
            ])
            self.assertEqual(module.automotive_payload_violations(names), [])
            names.remove(f"{prefix}lib/{abis[-1]}/libavcodec.so")
            violations = module.automotive_payload_violations(names)
            self.assertEqual(len(violations), 1)
            self.assertIn(abis[-1], violations[0])
            self.assertIn("libavcodec.so", violations[0])
        self.assertTrue(module.automotive_payload_violations([]))
        partial = self.audio_payload() + ["lib/x86_64/libflutter.so"]
        self.assertIn("x86_64", module.automotive_payload_violations(partial)[0])

    def test_final_payload_rejects_removed_consumers_in_any_bundle_module(self):
        removed = [
            "libLiteRt.so", "libLiteRtDispatch_Samsung.so", "libLiteCore.so",
            "libplezy_litert_motion.so", "libQnnHtp.so", "libopenvino.so.2620", "libtbb.so.12",
            "libdovi_bridge.so", "libmgba_libretro.so", "libplezy_retro_worker.so",
            "libmoonlight-core.so", "libplezy_steam.so", "libmilkrust_native.so", "libplezy_milkrust_host.so",
            "libflutter_whisper_plugin.so", "libonnxruntime.so", "libsherpa-onnx-c-api.so",
            "libtranslate_jni.so", "libmlkit_google_ocr_pipeline.so", "libpdfium.so", "libpdfrx_pdfium_gate.so",
        ]
        for filename in removed:
            with self.subTest(filename=filename):
                names = self.audio_payload("base/") + [f"unexpected_feature/lib/arm64-v8a/{filename}"]
                errors = module.automotive_payload_violations(names)
                self.assertEqual(len(errors), 1)
                self.assertIn(filename, errors[0])
        for asset in ["litert/models/gpu.xz", "anvil/contexts/model.bin", "romm-notices/shared/source.tar.xz",
                      "visualizer/preset.rmpack", "mlkit-google-ocr-models/model.bin",
                      "flutter_assets/assets/reader/index.html", "flutter_assets/assets/shaders/packed/test.xz",
                      "flutter_assets/assets/visualizer/preset.rmpack", "flutter_assets/packages/pdfrx/pdfium.wasm"]:
            with self.subTest(asset=asset):
                errors = module.automotive_payload_violations(self.audio_payload() + [f"feature/assets/{asset}"])
                self.assertEqual(len(errors), 1)
                self.assertIn(asset, errors[0])

    def test_zip_verifier_fails_invalid_zip_and_inspects_complete_inventory(self):
        target = self.root / "package.apk"
        target.write_bytes(b"not an APK")
        with self.assertRaisesRegex(ValueError, "Invalid Automotive"):
            module.verify_automotive_payload(target)
        with zipfile.ZipFile(target, "w") as archive:
            for name in self.audio_payload():
                archive.writestr(name, b"native")
            for i in range(80):
                archive.writestr(f"assets/retained-{i}.txt", b"retained")
            archive.writestr("assets/litert/models/gpu.xz", b"must not ship")
        errors = module.verify_automotive_payload(target)
        self.assertEqual(len(errors), 1)
        self.assertIn("gpu.xz", errors[0])
        with zipfile.ZipFile(target, "w") as archive:
            for name in self.audio_payload():
                archive.writestr(name, b"native")
        self.assertEqual(module.verify_automotive_payload(target), [])


if __name__ == "__main__":
    unittest.main()
