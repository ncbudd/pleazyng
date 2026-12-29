import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/navigation_tabs.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/core/prefs/ng_prefs.dart';
import 'package:plezy/ng/tv/focus/ng_back_ladder.dart';
import 'package:plezy/ng/tv/kit/ng_rows.dart';
import 'package:plezy/ng/tv/settings/ng_settings.dart';
import 'package:plezy/ng/tv/shell/ng_rail_entries.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/prefs.dart';
import '../harness/ng_tv_harness.dart';
import 'set_harness.dart';

/// The label of the row that holds focus.
String? _focusedLabel() {
  final context = FocusManager.instance.primaryFocus?.context;
  if (context == null) return null;
  String? found;
  void visit(Element e) {
    if (found != null) return;
    final w = e.widget;
    if (w is Text && w.data != null) {
      found = w.data;
      return;
    }
    e.visitChildElements(visit);
  }

  (context as Element).visitChildElements(visit);
  return found;
}

const _profile = 'p1';

const _choices = NgRailChoices(
  profileId: _profile,
  entries: [
    NgRailEntry(id: 'tab:watchlist', action: NgRailAction.tab, label: 'Watchlist', tab: NavigationTabId.watchlist),
    NgRailEntry(id: 'find-next', action: NgRailAction.findNext, label: 'Find your next'),
    NgRailEntry(id: 'tab:downloads', action: NgRailAction.tab, label: 'Downloads', tab: NavigationTabId.downloads),
  ],
);

void main() {
  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    UiHooks.tvSettings = ngTvSettings;
    await SettingsService.getInstance();
  });

  tearDown(() {
    UiHooks.tvSettings = null;
    SettingsService.resetForTesting();
  });

  final h = t.ng.s3.set.home;
  List<String> hidden() => SettingsService.instance.read(NgPrefs.railHiddenForProfile(_profile));

  /// Opens Home and sidebar inside a shell that offers [choices] and puts focus on the "Other sidebar items" row.
  Future<void> openOnRow(WidgetTester tester, {NgRailChoices choices = _choices}) async {
    await pumpNgTv(
      tester,
      Provider<NgRailChoices>.value(
        value: choices,
        child: settingsPage(NgSettingsCategory.home, ladder: NgBackLadder(onExit: () {})),
      ),
    );
    tester.state<NgSettingsState>(find.byType(NgSettings)).focusList();
    await tester.pumpAndSettle();
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    for (var i = 0; i < 8 && _focusedLabel() != h.sidebarItems; i++) {
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
    }
    expect(_focusedLabel(), h.sidebarItems);
  }

  testWidgets('the row is only there where a sidebar offers something to hide', (tester) async {
    await pumpNgTv(tester, settingsPage(NgSettingsCategory.home));
    await tester.pumpAndSettle();
    expect(find.text(h.librariesInSidebar), findsOneWidget);
    expect(find.text(h.sidebarItems), findsNothing);

    await pumpNgTv(
      tester,
      Provider<NgRailChoices>.value(
        value: const NgRailChoices(profileId: _profile, entries: []),
        child: settingsPage(NgSettingsCategory.home),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(h.sidebarItems), findsNothing);
  });

  testWidgets('a switch per entry: off hides it for this profile, on brings it back', (tester) async {
    await openOnRow(tester);
    await pressKey(tester, LogicalKeyboardKey.select);
    expect(find.byType(NgSwitchRow), findsNWidgets(3));
    expect(_focusedLabel(), 'Watchlist');

    await pressKey(tester, LogicalKeyboardKey.select);
    expect(hidden(), ['tab:watchlist']);
    await pressKey(tester, LogicalKeyboardKey.arrowDown);
    await pressKey(tester, LogicalKeyboardKey.arrowDown);
    expect(_focusedLabel(), 'Downloads');
    await pressKey(tester, LogicalKeyboardKey.select);
    expect(hidden(), ['tab:watchlist', 'tab:downloads']);

    // The focus stays on the row that was switched, and switching it again shows the entry.
    expect(_focusedLabel(), 'Downloads');
    await pressKey(tester, LogicalKeyboardKey.select);
    expect(hidden(), ['tab:watchlist']);
    // Another profile's sidebar is untouched.
    expect(SettingsService.instance.read(NgPrefs.railHiddenForProfile('p2')), isEmpty);
  });

  testWidgets('a shelf that shares its name with a page says it is the Files and books one', (tester) async {
    await openOnRow(
      tester,
      choices: const NgRailChoices(
        profileId: _profile,
        entries: [
          NgRailEntry(id: 'music', action: NgRailAction.music, label: 'Music'),
          NgRailEntry(id: 'source:music', action: NgRailAction.library, label: 'Music', libraryKey: 'source:music'),
          NgRailEntry(id: 'source:comics', action: NgRailAction.library, label: 'Comics', libraryKey: 'source:comics'),
        ],
      ),
    );
    await pressKey(tester, LogicalKeyboardKey.select);
    expect(find.text('Music'), findsNWidgets(2));
    expect(find.text(t.fileSources.title), findsOneWidget);
    await pressKey(tester, LogicalKeyboardKey.arrowDown);
    await pressKey(tester, LogicalKeyboardKey.select);
    expect(hidden(), ['source:music']);
  });

  testWidgets('the row says how many are hidden, counting only entries the sidebar still offers', (tester) async {
    await SettingsService.instance.write(NgPrefs.railHiddenForProfile(_profile), ['find-next', 'source:gone']);
    await openOnRow(tester);
    expect(find.text(h.sidebarItemsHidden(count: '1')), findsOneWidget);

    await pressKey(tester, LogicalKeyboardKey.select);
    await pressKey(tester, LogicalKeyboardKey.select);
    // The removed source's id is kept, so the entry stays hidden if the source comes back.
    expect(hidden(), ['find-next', 'source:gone', 'tab:watchlist']);
    await pressKey(tester, LogicalKeyboardKey.escape);
    expect(_focusedLabel(), h.sidebarItems, reason: 'Back returns to the row');
    expect(find.text(h.sidebarItemsHidden(count: '2')), findsOneWidget);
  });
}
