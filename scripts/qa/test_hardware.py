# SPDX-License-Identifier: GPL-3.0-or-later
import copy
import http.client
import json
import tempfile
import threading
import unittest
from pathlib import Path

from scripts.qa import hardware


class Reports(unittest.TestCase):
    def setUp(self):
        catalog = hardware.HERE.parents[1] / "docs/product/capabilities.json"
        self.templates = dict(hardware.reports(json.loads(catalog.read_text(encoding="utf-8"))))
        self.base = self.templates["xboxSeriesX"]
        self.data = copy.deepcopy(self.base)
        self.data.update(model="X", firmware="test", build="test", distribution="direct", display="test")
        for case in self.data["cases"].values():
            case.update(status="pass", evidence="mock")

    def test_device_isolation_and_scope(self):
        self.assertEqual(hardware.validate(self.base, self.data), [])
        for platform in ["xboxSeriesS", "switch2", "freebsd", "ps5", "roku"]:
            with self.assertRaises(ValueError):
                hardware.validate(self.templates[platform], self.data)
        self.assertIn("watchTogether", self.templates["switch2"]["cases"])
        self.assertNotIn("modeTest", self.templates["switch2"]["cases"])

    def test_missing_evidence_and_unsupported_cases(self):
        case = self.data["cases"]["p7fel"]
        for state in ["untested", "automatic"]:
            case["status"] = state
            with self.assertRaises(ValueError):
                hardware.validate(self.base, self.data)
        for state in ["blocked", "failed", "unsupported"]:
            case["status"] = state
            self.assertEqual(hardware.validate(self.base, self.data), ["p7fel=" + state])
        case.update(status="pass", evidence=" ")
        with self.assertRaises(ValueError):
            hardware.validate(self.base, self.data)
        del self.data["cases"]["p7fel"]
        with self.assertRaises(ValueError):
            hardware.validate(self.base, self.data)


class Fixtures(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name)
        (self.root / "media").mkdir()
        self.file = self.root / "media" / "sync.mp4"
        self.file.write_bytes(b"0123456789")
        self.manifest = {"media": {"sync.mp4": hardware.digest(self.file)}}

    def test_seek_and_path_boundary(self):
        with hardware.serve_files(self.root, self.manifest, "127.0.0.1", 0) as server:
            thread = threading.Thread(target=server.serve_forever, daemon=True)
            thread.start()
            try:
                def request(path, region=None, method="GET"):
                    client = http.client.HTTPConnection("127.0.0.1", server.server_port, timeout=5)
                    try:
                        client.request(method, path, headers={"Range": region} if region else {})
                        response = client.getresponse()
                        return response.status, response.read(), response.getheader("Content-Range")
                    finally:
                        client.close()

                self.assertEqual(request("/sync.mp4", method="HEAD"), (200, b"", None))
                self.assertEqual(request("/sync.mp4?angle=2", "bytes=3-5"), (206, b"345", "bytes 3-5/10"))
                self.assertEqual(request("/sync.mp4", "bytes=-2")[1], b"89")
                self.assertEqual(request("/sync.mp4", "bytes=6-")[1], b"6789")
                for region in ["bytes=-0", "bytes=10-", "bytes=8-2", "bytes=1-2,4-5"]:
                    self.assertEqual(request("/sync.mp4", region)[0], 416)
                for path in ["/", "/../manifest.json", "/reports/linux.json", "/%2e%2e/hardware.py"]:
                    self.assertEqual(request(path)[0], 404)
            finally:
                server.shutdown()
                thread.join()

    def test_tampering(self):
        self.file.write_bytes(b"other")
        with self.assertRaises(ValueError):
            hardware.serve_files(self.root, self.manifest, "127.0.0.1", 0)
        self.file.unlink()
        (self.root / "private").write_bytes(b"0123456789")
        self.file.symlink_to(self.root / "private")
        with self.assertRaises(ValueError):
            hardware.serve_files(self.root, self.manifest, "127.0.0.1", 0)


if __name__ == "__main__":
    unittest.main()
