"""Check the native menu against the Flutter TV categories on every host run."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]


class TvRoutes(unittest.TestCase):
    def test_more_sheet_choices(self):
        flutter = (ROOT / "lib/ng/tv/player/ng_player_more.dart").read_text()
        native = (ROOT / "ps5/native/playback_tools.hpp").read_text()
        tempo = (ROOT / "ps5/native/tempo.h").read_text()

        def choices(source, pattern):
            match = re.search(pattern, source)
            self.assertIsNotNone(match)
            return [float(value) for value in match.group(1).split(",") if value.strip()]

        for name, local, source in (("speeds", "plz_speeds", tempo),
                                    ("zooms", "zooms", native),
                                    ("sleepMinutes", "sleeps", native)):
            with self.subTest(name=name):
                expected = choices(flutter, rf"\b{name} = \[([^\]]+)\]")
                actual = choices(source, rf"\b{local}\[\]=\{{([^}}]+)\}}")
                if name == "sleepMinutes":
                    expected = [0, -1] + expected  # Off and end of video
                else:
                    expected = [round(v * 100) for v in expected]
                self.assertEqual(actual, expected)

    def test_settings_categories(self):
        flutter = (ROOT / "lib/ng/tv/settings/ng_settings.dart").read_text()
        enum = flutter.split("enum NgSettingsCategory {", 1)[1].split(";", 1)[0]
        keys = re.findall(r"^\s*(\w+)\('", enum, re.MULTILINE)
        labels = {
            "profiles": "Profiles", "servers": "Servers", "playback": "Playback",
            "audio": "Audio and subtitles", "home": "Home and sidebar",
            "appearance": "Appearance", "remote": "Remote and buttons",
            "liveTv": "Live TV", "downloads": "Downloads", "services": "Services",
            "parental": "Parental controls", "language": "Language",
            "notifications": "Notifications", "system": "System", "help": "Help",
            "about": "About",
        }
        self.assertEqual(set(keys), set(labels))
        hub = (ROOT / "ps5/native/tv_sections.hpp").read_text()
        menu = hub.split("void settingsMenu(){", 1)[1].split("\n    }", 1)[0]
        self.assertIn('add("Search"', menu)
        rows = re.findall(r'^        category\("([^"]+)"', menu, re.MULTILINE)
        self.assertEqual(rows, [labels[key] for key in keys])

    def test_player_preferences_round_trip_keys(self):
        # Unsupported keys would silently disappear on an actual console.
        options = (ROOT / "ps5/native/tv_player_settings.hpp").read_text()
        adapter = (ROOT / "ps5/integrate.py").read_text()
        keys = re.findall(r'^\s*\{"(\w+)",".*?",(?:languages|sizes|backgrounds|delays|\{)', options, re.MULTILINE)
        switches = re.findall(r'toggle\("(\w+)",', options)
        self.assertEqual(len(set(keys + switches)), 32)
        self.assertFalse(set(keys).intersection(switches))
        self.assertTrue({"motionSmoothing", "hdrOutputMode", "decoderPreference", "hdrPeak"} <= set(keys))
        self.assertTrue({"aiRestore", "matchVideoRate", "audioPassthrough"} <= set(switches))
        for kind, fields in (("INT", keys), ("BOOL", switches)):
            for key in fields:
                with self.subTest(field=key):
                    self.assertIn(f'PLZ_IMPORT_{kind}("{key}",', adapter)
                    self.assertIn(f'PLZ_EXPORT_{kind}("{key}",', adapter)
