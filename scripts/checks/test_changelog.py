import unittest

from scripts.changelog import is_release_worthy


class ChangelogClassificationTests(unittest.TestCase):
    def test_native_test_sources_do_not_require_release_notes(self):
        for path in (
            "linux/runner/mpv/hdr10plus_compute_test.cc",
            "linux/runner/mpv/carrier_test.cpp",
            "linux/runner/mpv/frame_test.c",
            "ios/RunnerTests/player_test.mm",
            "macos/RunnerTests/player_test.m",
        ):
            with self.subTest(path=path):
                self.assertFalse(is_release_worthy(path))

    def test_package_lockfiles_do_not_require_release_notes(self):
        for path in (
            "packages/shared_preferences_linux/pubspec.lock",
            "packages/nested/example/pubspec.lock",
        ):
            with self.subTest(path=path):
                self.assertFalse(is_release_worthy(path))

    def test_root_lockfile_remains_release_worthy(self):
        self.assertTrue(is_release_worthy("pubspec.lock"))

    def test_native_production_sources_still_require_release_notes(self):
        self.assertTrue(is_release_worthy("linux/runner/mpv/hdr10plus_compute.cc"))


if __name__ == "__main__":
    unittest.main()
