import json
from pathlib import Path
import tempfile
import unittest
from zipfile import ZipFile

from roku.package import ROOT, build_package


class GameQualityTests(unittest.TestCase):
    def test_both_receivers_follow_the_same_gateway_setting(self):
        catalog = json.loads((ROOT.parent / "docs/product/capabilities.json").read_text())
        with tempfile.TemporaryDirectory() as scratch:
            output = Path(scratch) / "pleazyng-roku.zip"
            build_package(ROOT, output)
            with ZipFile(output) as channel:
                scene = channel.read("components/PleazyngScene.brs").decode()
                worker = channel.read("components/SteamGameTask.brs").decode()
        self.assertIn('m.gameSettings.Read("video") = "720p"', scene)
        self.assertIn('mode:mode, hd:m.gameHD', scene)
        self.assertIn('if invite.hd = true then start.AddHeader("X-Pleazyng-Video", "720p")', worker)
        for name in ("moonlight", "steamRemotePlay"):
            row = catalog["features"][name]["platformOverrides"]["roku"]
            self.assertEqual(row["backend"], "jpeg-wav-gateway")
            self.assertEqual(row["limits"]["maxHeight"], 720)
            self.assertFalse(row["limits"]["hdr"])
