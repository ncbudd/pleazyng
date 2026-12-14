import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/shell/ng_shell_rules.dart';

void main() {
  group('ngShouldRebindAfterReconnect', () {
    test('truth table', () {
      const cases = [
        (active: false, connected: false, online: false, offline: false, expected: false),
        (active: false, connected: false, online: false, offline: true, expected: false),
        (active: false, connected: false, online: true, offline: false, expected: false),
        (active: false, connected: false, online: true, offline: true, expected: false),
        (active: false, connected: true, online: false, offline: false, expected: false),
        (active: false, connected: true, online: false, offline: true, expected: false),
        (active: false, connected: true, online: true, offline: false, expected: false),
        (active: false, connected: true, online: true, offline: true, expected: false),
        (active: true, connected: false, online: false, offline: false, expected: true),
        (active: true, connected: false, online: false, offline: true, expected: false),
        (active: true, connected: false, online: true, offline: false, expected: true),
        (active: true, connected: false, online: true, offline: true, expected: true),
        (active: true, connected: true, online: false, offline: false, expected: false),
        (active: true, connected: true, online: false, offline: true, expected: false),
        (active: true, connected: true, online: true, offline: false, expected: false),
        (active: true, connected: true, online: true, offline: true, expected: false),
      ];

      for (final c in cases) {
        expect(
          ngShouldRebindAfterReconnect(
            hasActiveProfile: c.active,
            hasVisibleConnectedServers: c.connected,
            hasManagerOnlineServers: c.online,
            hasKnownOfflineServers: c.offline,
          ),
          c.expected,
          reason: '$c',
        );
      }
    });
  });

  group('ngShouldRenderOffline', () {
    test('truth table', () {
      const cases = [
        (provider: false, startup: false, connected: false, expected: false),
        (provider: false, startup: false, connected: true, expected: false),
        (provider: false, startup: true, connected: false, expected: true),
        (provider: false, startup: true, connected: true, expected: false),
        (provider: true, startup: false, connected: false, expected: true),
        (provider: true, startup: false, connected: true, expected: true),
        (provider: true, startup: true, connected: false, expected: true),
        (provider: true, startup: true, connected: true, expected: true),
      ];

      for (final c in cases) {
        expect(
          ngShouldRenderOffline(
            providerOffline: c.provider,
            startupOfflineUntilConnected: c.startup,
            hasVisibleConnectedServers: c.connected,
          ),
          c.expected,
          reason: '$c',
        );
      }
    });
  });

  group('ngShouldPassBackToSystem', () {
    test('truth table covering every gating argument', () {
      const cases = [
        (
          passthrough: true,
          profile: false,
          overlay: false,
          routeCurrent: true,
          railOpen: false,
          visibleTabs: true,
          tabRoot: true,
          expected: true,
        ),
        (
          passthrough: false,
          profile: false,
          overlay: false,
          routeCurrent: true,
          railOpen: false,
          visibleTabs: true,
          tabRoot: true,
          expected: false,
        ),
        (
          passthrough: true,
          profile: true,
          overlay: false,
          routeCurrent: true,
          railOpen: false,
          visibleTabs: true,
          tabRoot: true,
          expected: false,
        ),
        (
          passthrough: true,
          profile: false,
          overlay: true,
          routeCurrent: true,
          railOpen: false,
          visibleTabs: true,
          tabRoot: true,
          expected: false,
        ),
        (
          passthrough: true,
          profile: false,
          overlay: false,
          routeCurrent: false,
          railOpen: false,
          visibleTabs: true,
          tabRoot: true,
          expected: false,
        ),
        (
          passthrough: true,
          profile: false,
          overlay: false,
          routeCurrent: true,
          railOpen: true,
          visibleTabs: true,
          tabRoot: true,
          expected: false,
        ),
        (
          passthrough: true,
          profile: false,
          overlay: false,
          routeCurrent: true,
          railOpen: false,
          visibleTabs: false,
          tabRoot: true,
          expected: false,
        ),
        (
          passthrough: true,
          profile: false,
          overlay: false,
          routeCurrent: true,
          railOpen: false,
          visibleTabs: true,
          tabRoot: false,
          expected: false,
        ),
      ];

      for (final c in cases) {
        expect(
          ngShouldPassBackToSystem(
            supportsSystemBackPassthrough: c.passthrough,
            isShowingProfileSelection: c.profile,
            isOverlaySheetOpen: c.overlay,
            isRouteCurrent: c.routeCurrent,
            isRailOpen: c.railOpen,
            hasVisibleTabs: c.visibleTabs,
            isCurrentTabRoot: c.tabRoot,
          ),
          c.expected,
          reason: '$c',
        );
      }
    });
  });

  group('ngShouldInvalidateAfterRebind', () {
    test('truth table covering profile match and binding transition', () {
      const cases = [
        (prev: 'p1', curr: 'p1', wasBinding: true, isBinding: false, expected: true),
        (prev: null, curr: null, wasBinding: true, isBinding: false, expected: true),
        (prev: 'p1', curr: 'p2', wasBinding: true, isBinding: false, expected: false),
        (prev: 'p1', curr: null, wasBinding: true, isBinding: false, expected: false),
        (prev: null, curr: 'p1', wasBinding: true, isBinding: false, expected: false),
        (prev: 'p1', curr: 'p1', wasBinding: false, isBinding: false, expected: false),
        (prev: 'p1', curr: 'p1', wasBinding: true, isBinding: true, expected: false),
        (prev: 'p1', curr: 'p1', wasBinding: false, isBinding: true, expected: false),
      ];

      for (final c in cases) {
        expect(
          ngShouldInvalidateAfterRebind(
            previousProfileId: c.prev,
            currentProfileId: c.curr,
            wasBindingPreviously: c.wasBinding,
            isBindingNow: c.isBinding,
          ),
          c.expected,
          reason: '$c',
        );
      }
    });
  });
}
