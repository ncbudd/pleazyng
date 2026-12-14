import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/navigation/navigation_tabs.dart';
import 'package:plezy/navigation/shell_duties.dart';

/// A shell that is nothing but the duties: proves a second shell can take them on without MainScreen.
class _DutiesHost extends StatefulWidget {
  const _DutiesHost();

  @override
  State<_DutiesHost> createState() => _DutiesHostState();
}

class _DutiesHostState extends State<_DutiesHost> with ShellDutiesMixin<_DutiesHost> {
  final selected = <NavigationTabId>[];
  var refreshes = 0;

  @override
  List<NavigationTab> get shellVisibleTabs => const [];
  @override
  NavigationTabId get shellCurrentTab => NavigationTabId.discover;
  @override
  void selectShellTab(NavigationTabId tab, {bool focusSearchInput = true}) => selected.add(tab);
  @override
  void focusShellHomeItem() {}
  @override
  void submitShellSearchQuery(String query) {}
  @override
  void refreshContentTabs() => refreshes++;
  @override
  void primeContentTabs() => refreshes++;
  @override
  void fullRefreshContentTabs() => refreshes++;
  @override
  bool get shellIsOffline => true;
  @override
  bool get shellRouteIsCurrent => true;
  @override
  bool get shellOverlaySheetOpen => false;
  @override
  bool get shellShouldPassBackToSystem => false;
  @override
  bool get shellStartedOffline => true;
  @override
  bool get shellInitialPromptHandled => true;

  @override
  void dispose() {
    disposeShellDuties();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

void main() {
  testWidgets('a host with only the duties starts idle and tears down cleanly', (tester) async {
    await tester.pumpWidget(const _DutiesHost());
    final state = tester.state<_DutiesHostState>(find.byType(_DutiesHost));

    expect(state.isShowingProfileSelection, isFalse);
    expect(state.showContentScreensaver, isFalse);
    expect(state.currentScreensaverMedia, isNull);
    expect(state.startupServicesPrimed, isFalse);

    // Offline: startup work waits for a server and arms nothing.
    state.scheduleScreensaver();
    state.updateTvBackPassthrough();
    state.resetBackToExit();

    // With no screensaver up a key passes through to the app.
    const down = KeyDownEvent(
      physicalKey: PhysicalKeyboardKey.arrowDown,
      logicalKey: LogicalKeyboardKey.arrowDown,
      timeStamp: Duration.zero,
    );
    expect(state.handleScreensaverHardwareKey(down), isFalse);
    state.dismissContentScreensaver();

    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.takeException(), isNull);
  });
}
