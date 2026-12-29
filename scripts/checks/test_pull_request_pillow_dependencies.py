#!/usr/bin/env python3
"""Keep the pinned Pillow source build's native libraries on hosted CI."""
from pathlib import Path
import unittest

import yaml


ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = ROOT / ".github/workflows/pull-request.yml"


class PullRequestPillowDependenciesTest(unittest.TestCase):
    def test_pillow_build_libraries_are_installed_before_branding_dependencies(self):
        jobs = yaml.safe_load(WORKFLOW.read_text(encoding="utf-8"))["jobs"]
        steps = jobs["analysis"]["steps"]
        names = [step.get("name", "") for step in steps]
        apt_index = names.index("Install system dependencies")
        branding_index = names.index("Install pinned branding check dependencies")
        apt_step = steps[apt_index]["run"]

        self.assertIn("libjpeg-dev", apt_step)
        self.assertIn("libwebp-dev", apt_step)
        self.assertIn("zlib1g-dev", apt_step)
        self.assertLess(apt_index, branding_index)
        self.assertIn("scripts/codegen/requirements-branding.txt", steps[branding_index]["run"])


if __name__ == "__main__":
    unittest.main()
