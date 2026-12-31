"""Guard the ICC helper's mailbox arbitration against the old critical-flag path."""
from pathlib import Path
import unittest


class DvHelperSource(unittest.TestCase):
    def setUp(self):
        self.source = Path("ps5/dv-helper/dv_helper.c").read_text()

    def test_quiesce_does_not_change_critical_flag(self):
        # Setting 0x1082 redirects racing kernel callers to the slow path,
        # which ignores it and can still submit to the mailbox.
        self.assertNotIn("wrk(icc_state + 0x1082", self.source)
        self.assertIn("rdk(icc_state + 0x1081, flags, sizeof(flags))", self.source)
        self.assertIn("now_flags[0] || now_flags[1] || now_flags[3]", self.source)
        self.assertIn("rdk(icc_state + 0x70", self.source)
        self.assertIn("rd16(regs + 4) != 0", self.source)
        self.assertIn("stable >= 15", self.source)

    def test_single_helper_owns_mailbox(self):
        self.assertIn("flock(owner_fd, LOCK_EX | LOCK_NB)", self.source)
        self.assertIn("pleazyng-icc-helper.lock", self.source)


if __name__ == "__main__":
    unittest.main()
