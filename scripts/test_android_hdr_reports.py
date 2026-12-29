# SPDX-License-Identifier: GPL-3.0-or-later
import argparse
import io
import json
from pathlib import Path
import re
import subprocess
import unittest
from contextlib import redirect_stdout
from unittest.mock import patch

if __package__:
    from . import test_android_hdr_device as device
else:
    import test_android_hdr_device as device

CLIP = dict(profile=8, compatibility=1, transfer=6, packets=24, width=3840, height=2160)
PLUS = dict(route="plus", ended=True, sourceProfile=8, width=3840, height=2160, decoder="hevc",
            firstFrameMs=230, dropped=0, stalls=0, queued=24, rendered=24, mime="video/hevc", transfer=6,
            removedRpu=24, removedEl=0, generated=24, budgetTrips=0, decoderSupportsPlus=True, displayTypes=[2, 4])


class AndroidHdrReports(unittest.TestCase):
    def test_source_requires_matching_decoded_frames_and_metadata(self):
        hlg = ("frame|pix_fmt=yuv420p10le|color_range=tv|color_space=bt2020nc|color_primaries=bt2020|"
               "color_transfer=arib-std-b67|side_data_type=Dolby Vision RPU Data|"
               "side_data_type=Dolby Vision Metadata|")
        device.validate_pictures([hlg], 1, 7, False)
        for frames in ([], [hlg, hlg], [hlg.replace("Metadata", "unknown")], [hlg.replace("tv", "pc")],
                       [hlg.replace("arib-std-b67", "bt2020-10")], [hlg.replace("bt2020nc", "bt709")]):
            with self.assertRaises(ValueError):
                device.validate_pictures(frames, 1, 7, False)
        pq = hlg.replace("arib-std-b67", "smpte2084") + "side_data_type=HDR Dynamic Metadata SMPTE2094-40"
        device.validate_pictures([pq], 1, 6, False)
        with self.assertRaises(ValueError):
            device.validate_pictures([pq], 1, 6, True)

    def test_pq_fallback_never_passes_as_full_coverage(self):
        self.assertEqual(device.issues(CLIP, "plus", PLUS), [])
        for bad in (dict(transfer=7), dict(ended=False), dict(decoderSupportsPlus=False), dict(generated=23), dict(displayTypes=[2]),
                    dict(dropped=1), dict(stalls=1), dict(queued=23), dict(budgetTrips=1), dict(removedRpu=0)):
            with self.subTest(bad=bad):
                self.assertTrue(device.issues(CLIP, "plus", PLUS | bad))

    def test_native_and_81_require_real_decoder_and_layer_evidence(self):
        native = PLUS | dict(route="native", decoderSupportsDv=True, displayDv=True,
                             mime="video/dolby-vision", removedRpu=0, convertedRpu=0, generated=0)
        self.assertFalse(device.issues(CLIP, "native", native))
        for bad in (dict(decoderSupportsDv=False), dict(displayDv=False), dict(mime="video/hevc"),
                    dict(removedEl=24), dict(convertedRpu=24), dict(removedRpu=24)):
            self.assertTrue(device.issues(CLIP, "native", native | bad))
        seven = CLIP | dict(profile=7, compatibility=6)
        converted = native | dict(sourceProfile=7, route="dv81", removedEl=24, convertedRpu=24, rpuErrors=0)
        self.assertFalse(device.issues(seven, "dv81", converted))
        for bad in (dict(convertedRpu=23), dict(rpuErrors=1), dict(removedEl=0)):
            self.assertTrue(device.issues(seven, "dv81", converted | bad))
        self.assertTrue(device.issues(CLIP, "dv81", converted))

    def test_hlg_and_sdr_cannot_pass_as_pq(self):
        for compat, transfer in [(2, 3), (4, 7)]:
            clip = CLIP | dict(compatibility=compat, transfer=transfer)
            report = PLUS | dict(route="base", generated=0)
            self.assertTrue(device.issues(clip, "base", report))
            self.assertFalse(device.issues(clip, "base", report | dict(transfer=transfer)))
            self.assertTrue(device.issues(clip, "plus", PLUS))

    def test_device_transfer_cleanup_and_report(self):
        args = argparse.Namespace(adb="adb", serial="test", dvfel=False, clip=Path(__file__),
                                  route="plus", timeout=20)
        output = "INSTRUMENTATION_STATUS: hdrReport=" + json.dumps(PLUS) + "\nINSTRUMENTATION_CODE: -1\n"
        for success in (True, False):
            reply = subprocess.CompletedProcess([], 0, stdout=output) if success else subprocess.TimeoutExpired([], 1)
            with patch.object(subprocess, "run", side_effect=[None, reply, None]) as command:
                if success:
                    with redirect_stdout(io.StringIO()) as buf:
                        self.assertEqual(device.run(args, CLIP), 0)
                    self.assertEqual(json.loads(buf.getvalue())["physicalSignal"], "unverified")
                else:
                    with self.assertRaises(subprocess.TimeoutExpired):
                        device.run(args, CLIP)
                sent, started, removed = [call.args[0][-1] for call in command.call_args_list]
                name = re.search(r"dvtest-[a-f0-9]{16}[.]py", sent).group()
                self.assertIn(name, started)
                self.assertEqual(removed, f"run-as {device.APP} rm -f cache/{name}")
                self.assertNotIn(__file__, sent)


if __name__ == "__main__":
    unittest.main()
