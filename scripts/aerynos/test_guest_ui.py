import os
from pathlib import Path
import sys
import unittest
from unittest.mock import patch


os.environ.setdefault('XDG_RUNTIME_DIR', '/tmp/pleazyng-guest-ui-tests')
sys.path.insert(0, str(Path(__file__).resolve().parent))

import guest_ui  # noqa: E402


class FakeApp:
    def __init__(self, name):
        self.name = name

    def get_name(self):
        return self.name


class FakeDesktop:
    def __init__(self, app_after_poll=1):
        self.app_after_poll = app_after_poll
        self.polls = 0
        self.app = FakeApp('pleazyng')

    def get_child_count(self):
        self.polls += 1
        return int(self.polls >= self.app_after_poll)

    def get_child_at_index(self, index):
        if index != 0 or self.polls < self.app_after_poll:
            raise IndexError(index)
        return self.app


class DesktopAppsTests(unittest.TestCase):
    def test_fresh_client_waits_until_pleazyng_is_registered(self):
        desktop = FakeDesktop(app_after_poll=3)
        with patch.object(guest_ui.time, 'sleep') as sleep:
            apps = guest_ui.desktop_apps(desktop, 'dump', timeout=1)

        self.assertEqual(apps, [desktop.app])
        self.assertEqual(desktop.polls, 3)
        self.assertEqual(sleep.call_count, 2)

    def test_dump_all_does_not_wait_for_a_specific_application(self):
        desktop = FakeDesktop(app_after_poll=3)
        with patch.object(guest_ui.time, 'sleep') as sleep:
            apps = guest_ui.desktop_apps(desktop, 'dump-all', timeout=1)

        self.assertEqual(apps, [])
        self.assertEqual(desktop.polls, 1)
        sleep.assert_not_called()

    def test_empty_tree_is_returned_after_bounded_wait(self):
        desktop = FakeDesktop(app_after_poll=3)
        with patch.object(guest_ui.time, 'sleep') as sleep:
            apps = guest_ui.desktop_apps(desktop, 'dump', timeout=0)

        self.assertEqual(apps, [])
        self.assertEqual(desktop.polls, 1)
        sleep.assert_not_called()


class ShowingStateTests(unittest.TestCase):
    class StateSet:
        def __init__(self, states):
            self.states = states

        def contains(self, state):
            return state in self.states

    class Node:
        def __init__(self, states):
            self.states = states

        def get_state_set(self):
            return ShowingStateTests.StateSet(self.states)

    def test_only_visible_and_showing_nodes_qualify_for_interaction(self):
        visible = self.Node({guest_ui.Atspi.StateType.VISIBLE, guest_ui.Atspi.StateType.SHOWING})
        hidden = self.Node({guest_ui.Atspi.StateType.VISIBLE})
        obscured = self.Node({guest_ui.Atspi.StateType.SHOWING})

        self.assertTrue(guest_ui.is_showing(visible))
        self.assertFalse(guest_ui.is_showing(hidden))
        self.assertFalse(guest_ui.is_showing(obscured))

if __name__ == '__main__':
    unittest.main()
