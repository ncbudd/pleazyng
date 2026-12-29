# SPDX-License-Identifier: GPL-3.0-or-later
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import unittest

from generate_display_controls import pipe
from synthetic_dv_mp4 import attach_samples, decoder_configuration, first_slice


def atom(name, data):
    return struct.pack(">I4s", len(data) + 8, name) + data


def unit(data):
    return struct.pack(">I", len(data)) + data


class DisplayControls(unittest.TestCase):
    def test_decoder_failure_survives_successful_downstream_stage(self):
        with tempfile.TemporaryFile() as out:
            with self.assertRaises(subprocess.CalledProcessError) as caught:
                pipe([[sys.executable, "-c", "raise SystemExit(19)"],
                      [sys.executable, "-c", "import sys; sys.stdin.buffer.read()"]], out)
            self.assertEqual(caught.exception.returncode, 19)

    def test_prefix_keeps_aud_and_uses_the_picture_temporal_id(self):
        aud = unit(bytes([70, 1, 16]))
        slices = [unit(bytes([2, tid, 128])) for tid in (1, 3)]
        prefix = [bytes([78, 1, 4, i]) for i in (1, 2)]
        first = aud + slices[0]
        second = aud + slices[1]
        config = bytes([1]) + bytes(20) + bytes([3, 0])
        stsd = atom(b"stsd", struct.pack(">II", 0, 1) + atom(b"hvc1", bytes(78) + atom(b"hvcC", config)))
        stsz = atom(b"stsz", struct.pack(">5I", 0, 0, 2, len(first), len(second)))
        stco = atom(b"stco", struct.pack(">4I", 0, 2, 8, 8 + len(first)))
        movie = stsd + stsz + stco
        for name in (b"stbl", b"minf", b"mdia", b"trak", b"moov"):
            movie = atom(name, movie)
        with tempfile.TemporaryDirectory() as tmp:
            base, dest = Path(tmp) / "base", Path(tmp) / "plus"
            base.write_bytes(atom(b"mdat", first + second) + movie)
            attach_samples(base, dest, prefix, b"", before_slice=True)
            self.assertEqual(decoder_configuration(dest, b"hvcC"), config)
            inserted = aud + unit(prefix[0]) + slices[0]
            payload = inserted + aud + unit(bytes([78, 3, 4, 2])) + slices[1]
            self.assertTrue(dest.read_bytes().startswith(atom(b"mdat", payload)))
            self.assertIn(struct.pack(">4I", 0, 2, 8, 8 + len(inserted)), dest.read_bytes())
            self.assertIn(struct.pack(">5I", 0, 0, 2, len(inserted), len(payload) - len(inserted)), dest.read_bytes())

    def test_reject_missing_or_truncated_first_slice(self):
        for bad in (b"", unit(bytes([70, 1, 16])), unit(bytes([2, 0, 128])),
                    unit(bytes([2, 1, 0])), unit(bytes([2, 1, 128]))[:-1]):
            with self.assertRaises(ValueError):
                first_slice(bad)


if __name__ == "__main__":
    unittest.main()
