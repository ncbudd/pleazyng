"""Keep pull requests manual and preserve post-merge checks."""

from pathlib import Path
import unittest

import yaml


WORKFLOWS = Path(__file__).resolve().parents[1] / ".github/workflows"


def triggers(path):
    events = yaml.load(path.read_text(encoding="utf-8"), Loader=yaml.BaseLoader)["on"]
    if isinstance(events, str):
        events = [events]
    return dict.fromkeys(events) if isinstance(events, list) else events


class IntegrationWorkflowConcurrencyTests(unittest.TestCase):
    def test_no_automatic_pr_or_topic_branch_runs(self):
        for path in WORKFLOWS.glob("*.y*ml"):
            with self.subTest(workflow=path.name):
                events = triggers(path)
                for event in events:
                    self.assertFalse(event.startswith("pull_request"), event)
                    self.assertNotIn(event, {"merge_group", "issue_comment", "check_run", "check_suite"})
                if "push" in events:
                    self.assertEqual(events["push"].get("branches"), ["main"])

    def test_review_suite_is_manual_only(self):
        self.assertEqual(set(triggers(WORKFLOWS / "pull-request.yml")), {"workflow_dispatch"})

    def test_specialist_suites_keep_manual_and_main_checks(self):
        for name in ("android-native-checks", "apple-compile", "native-lint", "native-patches"):
            with self.subTest(workflow=name):
                events = triggers(WORKFLOWS / f"{name}.yml")
                self.assertIn("workflow_dispatch", events)
                self.assertEqual(events["push"]["branches"], ["main"])


if __name__ == "__main__":
    unittest.main()
