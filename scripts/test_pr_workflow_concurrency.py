"""Keep automatic checks isolated for public pull requests."""

from pathlib import Path
import unittest

import yaml


WORKFLOWS = Path(__file__).resolve().parents[1] / ".github/workflows"
BRANCH_SCOPED_QA_WORKFLOWS = {
    "headless-interactive-qa.yml": {
        "branches": ["qa/headless-build-qualification-20261218"],
        "permissions": {"actions": "read", "contents": "read"},
    },
    "desktop-workspace-views.yml": {
        "branches": ["qa/headless-build-qualification-20261218"],
        "permissions": {"contents": "read"},
    },
    "linux-desktop-interactive-qa.yml": {
        "branches": ["qa/headless-build-qualification-20261218"],
        "permissions": {"contents": "read"},
    },
    "windows-desktop-interactive-qa.yml": {
        "branches": ["qa/headless-build-qualification-20261218"],
        "permissions": {"contents": "read"},
    },
    "macos-desktop-interactive-qa.yml": {
        "branches": ["qa/headless-build-qualification-20261218"],
        "permissions": {"contents": "read"},
    },
    "windows-uia-provider-probe.yml": {
        "branches": ["qa/headless-build-qualification-20261218"],
        "permissions": {"contents": "read"},
    },
}


def triggers(path):
    events = yaml.load(path.read_text(encoding="utf-8"), Loader=yaml.BaseLoader)["on"]
    if isinstance(events, str):
        events = [events]
    return dict.fromkeys(events) if isinstance(events, list) else events


class IntegrationWorkflowConcurrencyTests(unittest.TestCase):
    def test_no_unreviewed_or_untrusted_automation_events(self):
        for path in WORKFLOWS.glob("*.y*ml"):
            with self.subTest(workflow=path.name):
                events = triggers(path)
                for event in events:
                    self.assertNotIn(event, {"merge_group", "issue_comment", "check_run", "check_suite"})
                if "push" in events:
                    branch_scoped_qa = BRANCH_SCOPED_QA_WORKFLOWS.get(path.name)
                    if branch_scoped_qa is None:
                        expected_branches = ["main"]
                    else:
                        # These task workflows are constrained to the exact QA
                        # branch and retain their small, read-only permissions.
                        expected_branches = branch_scoped_qa["branches"]
                        permissions = yaml.load(path.read_text(encoding="utf-8"), Loader=yaml.BaseLoader)["permissions"]
                        self.assertEqual(permissions, branch_scoped_qa["permissions"])
                        self.assertTrue(events["push"].get("paths"))
                    self.assertEqual(events["push"].get("branches"), expected_branches)

    def test_review_suite_runs_for_main_pull_requests_and_manually(self):
        events = triggers(WORKFLOWS / "pull-request.yml")
        self.assertEqual(set(events), {"pull_request", "workflow_dispatch"})
        self.assertEqual(events["pull_request"].get("branches"), ["main"])
        self.assertEqual(events["pull_request"].get("types"), ["opened", "synchronize", "reopened"])

    def test_specialist_suites_keep_public_pr_manual_and_main_checks(self):
        for name in ("android-native-checks", "apple-compile", "native-lint", "native-patches"):
            with self.subTest(workflow=name):
                events = triggers(WORKFLOWS / f"{name}.yml")
                self.assertIn("pull_request", events)
                self.assertIn("workflow_dispatch", events)
                self.assertEqual(events["push"]["branches"], ["main"])


if __name__ == "__main__":
    unittest.main()
