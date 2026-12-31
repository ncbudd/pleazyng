"""Check the native menu against the Flutter TV categories on every host run."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[2]


class TvRoutes(unittest.TestCase):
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
        rows = re.findall(r'^        add\("([^"]+)"', menu, re.MULTILINE)
        self.assertEqual(rows, [labels[key] for key in keys])

    def test_player_preferences_round_trip_keys(self):
        # Unsupported keys would silently disappear on an actual console.
        options = (ROOT / "ps5/native/tv_player_settings.hpp").read_text()
        adapter = (ROOT / "ps5/integrate.py").read_text()
        keys = re.findall(r'^\s*\{"(\w+)",".*?",(?:languages|sizes|backgrounds|delays|\{)', options, re.MULTILINE)
        switches = re.findall(r'toggle\("(\w+)",', options)
        self.assertEqual(len(set(keys + switches)), 23)
        for kind, fields in (("INT", keys), ("BOOL", switches)):
            for key in fields:
                with self.subTest(field=key):
                    self.assertIn(f'PLZ_IMPORT_{kind}("{key}",', adapter)
                    self.assertIn(f'PLZ_EXPORT_{kind}("{key}",', adapter)
