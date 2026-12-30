#!/usr/bin/env python3
"""AT-SPI client for the installed release app; no application test build needed."""
import contextlib
import io
import json
import os
from pathlib import Path
import socket
import sys
import time

SOCKET = Path(os.environ['XDG_RUNTIME_DIR']) / 'pleazyng-ui-qa.sock'


def connect_with_retry(path=SOCKET, timeout=30, interval=0.1):
    deadline = time.monotonic() + timeout
    while True:
        client = socket.socket(socket.AF_UNIX)
        client.settimeout(timeout)
        try:
            client.connect(str(path))
            return client
        except (FileNotFoundError, ConnectionRefusedError) as error:
            client.close()
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise TimeoutError(f'Accessibility QA socket did not become ready: {path}') from error
            time.sleep(min(interval, remaining))


if len(sys.argv) > 1 and sys.argv[1] == 'request':
    with connect_with_retry() as client:
        client.sendall((json.dumps(sys.argv[2:]) + '\n').encode())
        with client.makefile('rb') as stream:
            result = json.loads(stream.readline(1024 * 1024))
    if 'error' in result:
        raise RuntimeError(result['error'])
    print(json.dumps(result['result']))
    sys.exit(0)

import gi

gi.require_version('Atspi', '2.0')
from gi.repository import Atspi, GLib


def walk(node, depth=0):
    if depth > 32:
        return
    try:
        yield node
        for i in range(node.get_child_count()):
            yield from walk(node.get_child_at_index(i), depth + 1)
    except Exception:
        return


def diagnostic_node(node, tree_index=None):
    def read(call, fallback=None):
        try:
            return call()
        except Exception:
            return fallback

    actions = read(node.get_action_iface)
    action_names = []
    if actions is not None:
        count = read(actions.get_n_actions, 0) or 0
        for index in range(count):
            name = read(lambda: actions.get_action_name(index))
            if name is not None:
                action_names.append(name)

    states = read(node.get_state_set)
    state_names = []
    if states is not None:
        for name in ('ENABLED', 'SENSITIVE', 'FOCUSABLE', 'FOCUSED', 'VISIBLE', 'SHOWING', 'CHECKED', 'SELECTABLE'):
            state = getattr(Atspi.StateType, name, None)
            if state is not None and read(lambda: states.contains(state), False):
                state_names.append(name.lower())

    parents = []
    parent = read(node.get_parent)
    for _ in range(8):
        if parent is None:
            break
        parents.append({'name': read(parent.get_name, ''), 'role': read(parent.get_role_name, '')})
        parent = read(parent.get_parent)

    bounds = None
    component = read(node.get_component_iface)
    if component is not None:
        extents = read(lambda: component.get_extents(Atspi.CoordType.SCREEN))
        if extents is not None:
            bounds = {'x': extents.x, 'y': extents.y, 'width': extents.width, 'height': extents.height}

    return {
        'tree_index': tree_index,
        'name': read(node.get_name, ''),
        'description': read(node.get_description, ''),
        'role': read(node.get_role_name, ''),
        'child_count': read(node.get_child_count, 0),
        'actions': action_names,
        'states': state_names,
        'bounds': bounds,
        'parents': parents,
    }


def is_showing(node):
    try:
        states = node.get_state_set()
        return (
            states.contains(Atspi.StateType.VISIBLE)
            and states.contains(Atspi.StateType.SHOWING)
        )
    except Exception:
        return False


def desktop_apps(desktop, command, timeout=15):
    """Wait for Flutter's AT-SPI registration before taking a one-shot dump.

    A fresh client can connect to the registry before the running application
    has appeared in the desktop's child list. Return immediately for
    ``dump-all``; other commands wait only for Pleazyng's application object.
    """
    deadline = time.monotonic() + timeout
    while True:
        apps = []
        try:
            apps = [desktop.get_child_at_index(index) for index in range(desktop.get_child_count())]
        except Exception:
            apps = []
        if command == 'dump-all' or any('pleazyng' in (app.get_name() or '').lower() for app in apps):
            return apps
        if time.monotonic() >= deadline:
            return apps
        context = GLib.MainContext.default()
        while context.pending():
            context.iteration(False)
        time.sleep(0.1)


def main():
    command = sys.argv[1]
    desktop = Atspi.get_desktop(0)
    apps = desktop_apps(desktop, command)
    nodes = [node for app in apps if command == 'dump-all' or 'pleazyng' in (app.get_name() or '').lower() for node in walk(app)]
    if command == 'window-state':
        frames = [n for n in nodes if n.get_role_name() == 'frame']
        print(json.dumps([{'active': n.get_state_set().contains(Atspi.StateType.ACTIVE), 'focused': n.get_state_set().contains(Atspi.StateType.FOCUSED)} for n in frames]))
        return
    if command == 'dump-buttons':
        buttons = [(index, node) for index, node in enumerate(nodes) if node.get_role_name() == 'push button']
        print(json.dumps([diagnostic_node(node, index) for index, node in buttons]))
        return
    if command == 'dump-diagnostics':
        print(json.dumps([diagnostic_node(node, index) for index, node in enumerate(nodes)]))
        return
    if command in ('dump', 'dump-all', 'dump-visible'):
        if command == 'dump-visible':
            nodes = [node for node in nodes if is_showing(node)]
        print(json.dumps([{'name': n.get_name(), 'role': n.get_role_name()} for n in nodes]))
        return
    label = sys.argv[2]
    found = ([n for n in nodes if n.get_role_name() == label] if command == 'fill-role'
             else [n for n in nodes if (n.get_name() or '').split('\n', 1)[0] == label])
    if command == 'form-text' and label in ('Search · Settings', 'Search everything') and not found:
        # Flutter can replace a search field's placeholder name with its typed
        # value. Keep readback scoped to the one editable text node on Search.
        found = [n for n in nodes if n.get_role_name() == 'text']
    if command == 'fill-role' and len(found) != 1:
        raise RuntimeError('Expected one editable field with role ' + label)
    if command in ('click-visible', 'bounds-visible'):
        found = [node for node in found if is_showing(node)]
    if command in ('click-visible', 'bounds-visible') and not found:
        raise RuntimeError('Control is not showing: ' + label)
    if not found:
        raise RuntimeError(f'Control not found: {label}')
    node = found[0]
    if command == 'inspect':
        result = []
        current = node
        for _ in range(6):
            action = current.get_action_iface()
            result.append({'name': current.get_name(), 'role': current.get_role_name(), 'actions': ([action.get_action_name(i) for i in range(action.get_n_actions())] if action else []), 'children': [{'name': current.get_child_at_index(i).get_name(), 'role': current.get_child_at_index(i).get_role_name()} for i in range(current.get_child_count())]})
            current = current.get_parent()
    elif command == 'actions':
        action = node.get_action_iface()
        result = [action.get_action_name(i) for i in range(action.get_n_actions())] if action else []
    elif command in ('bounds', 'bounds-visible'):
        component = node.get_component_iface()
        if component is None:
            raise RuntimeError('Control has no accessible screen bounds: ' + label)
        bounds = component.get_extents(Atspi.CoordType.SCREEN)
        result = {'x': bounds.x, 'y': bounds.y, 'width': bounds.width, 'height': bounds.height}
    elif command == 'tap':
        action = node.get_action_iface()
        index = next(i for i in range(action.get_n_actions()) if action.get_action_name(i) == 'Tap')
        result = action.do_action(index)
    elif command in ('click', 'click-visible'):
        result = False
        for _ in range(10):
            action = node.get_action_iface()
            if action:
                names = [action.get_action_name(i).lower() for i in range(action.get_n_actions())]
                preferred = ('tap', 'click', 'press', 'activate', 'focus')
                choices = [i for desired in preferred for i, name in enumerate(names) if name == desired]
                if choices:
                    result = action.do_action(choices[0])
                    break
            node = node.get_parent()
            if node is None:
                break
        if not result:
            raise RuntimeError('No activation action for ' + label)
    elif command in ('fill', 'fill-role'):
        result = node.get_editable_text_iface().set_text_contents(sys.argv[3])
    elif command == 'form-text':
        if label not in ('Media address', 'Display name (optional)', 'Search · Settings', 'Search everything') or len(found) != 1:
            raise RuntimeError('Expected one authored non-secret QA text field')
        if node.get_role_name() == 'password text':
            raise RuntimeError('Protected text readback is forbidden')
        text = node.get_text_iface()
        if text is None:
            raise RuntimeError('Open media field has no accessible text')
        # Accessible.get_text() shadows Text.get_text() on PyGObject wrappers.
        result = Atspi.Text.get_text(text, 0, text.get_character_count())
    elif command == 'length':
        result = node.get_text_iface().get_character_count()
    elif command == 'state':
        result = node.get_state_set().contains(Atspi.StateType.CHECKED)
    else:
        raise ValueError(command)
    print(json.dumps(result))


def serve():
    # Keep one accessibility-bus client alive across the complete UI scenario.
    # Repeated short-lived clients churn GTK's key-event listener registration.
    SOCKET.unlink(missing_ok=True)
    with socket.socket(socket.AF_UNIX) as server:
        server.bind(str(SOCKET))
        SOCKET.chmod(0o600)
        server.listen(1)
        while True:
            client, _ = server.accept()
            with client, client.makefile('rb') as stream:
                try:
                    sys.argv = ['qa-ui', *json.loads(stream.readline(65536))]
                    context = GLib.MainContext.default()
                    for _ in range(100):
                        if not context.pending():
                            break
                        context.iteration(False)
                    output = io.StringIO()
                    with contextlib.redirect_stdout(output):
                        main()
                    result = {'result': json.loads(output.getvalue())}
                except Exception as error:
                    result = {'error': str(error)}
                client.sendall((json.dumps(result) + '\n').encode())


if __name__ == '__main__':
    if sys.argv[1] == 'serve':
        serve()
    else:
        main()
