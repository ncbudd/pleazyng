import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/focus/ng_back_ladder.dart';
import 'package:plezy/ng/tv/settings/ng_settings.dart';
import 'package:plezy/ng/tv/settings/ng_settings_about.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/widgets/setting_tile.dart';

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

  Future<NgSettingsState> open(WidgetTester tester, NgSettingsCategory category, {NgBackLadder? ladder}) async {
    await pumpNgTv(tester, settingsPage(category, ladder: ladder));
    final state = tester.state<NgSettingsState>(find.byType(NgSettings));
    state.focusList();
    await tester.pumpAndSettle();
    return state;
  }

  testWidgets('Right enters the pane on its first row; Left goes back to the list', (tester) async {
    await open(tester, NgSettingsCategory.downloads);
    expect(_focusedLabel(), t.ng.s3.set.cat.downloads);
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    expect(_focusedLabel(), ngSentenceCase(t.settings.downloadQuality));
    await pressKey(tester, LogicalKeyboardKey.arrowDown);
    expect(_focusedLabel(), t.ng.s3.set.downloads.saveTo);
    await pressKey(tester, LogicalKeyboardKey.arrowLeft);
    expect(_focusedLabel(), t.ng.s3.set.cat.downloads);
  });

  testWidgets('entering the pane again lands on its first row, not the row left earlier', (tester) async {
    await open(tester, NgSettingsCategory.downloads);
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    await pressKey(tester, LogicalKeyboardKey.arrowDown);
    await pressKey(tester, LogicalKeyboardKey.arrowDown);
    await pressKey(tester, LogicalKeyboardKey.arrowLeft);
    expect(_focusedLabel(), t.ng.s3.set.cat.downloads);
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    expect(_focusedLabel(), ngSentenceCase(t.settings.downloadQuality));
  });

  testWidgets('the remote can open search above the first category and return to the list', (tester) async {
    var searches = 0;
    await pumpNgTv(tester, settingsPage(NgSettingsCategory.profiles, onSearch: () => searches++));
    final state = tester.state<NgSettingsState>(find.byType(NgSettings));
    state.focusList();
    await tester.pumpAndSettle();
    await pressKey(tester, LogicalKeyboardKey.arrowUp);
    expect(_focusedLabel(), t.common.search);
    await pressKey(tester, LogicalKeyboardKey.select);
    expect(searches, 1);
    await pressKey(tester, LogicalKeyboardKey.arrowDown);
    expect(_focusedLabel(), t.ng.s3.set.cat.profiles);
  });

  testWidgets('a switch row flips its setting on OK', (tester) async {
    await open(tester, NgSettingsCategory.downloads);
    await pressKey(tester, LogicalKeyboardKey.arrowRight);
    await pressKey(tester, LogicalKeyboardKey.arrowDown);
    await pressKey(tester, LogicalKeyboardKey.arrowDown);
    final before = SettingsService.instance.read(SettingsService.downloadOnWifiOnly);
    await pressKey(tester, LogicalKeyboardKey.select);
    expect(SettingsService.instance.read(SettingsService.downloadOnWifiOnly), !before);
  });

  testWidgets('the pane follows the focused category after a moment', (tester) async {
    final state = await open(tester, NgSettingsCategory.downloads);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(state.category, NgSettingsCategory.downloads, reason: 'not before 150 ms');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(state.category, NgSettingsCategory.services);
    expect(find.text(t.ng.s3.set.cat.services), findsNWidgets(2), reason: 'the list row and the pane title');
  });

  testWidgets('OK opens a page as "Parent › Page"; Back returns to the row that opened it', (tester) async {
    NgSettingsAbout.debugVersion = '1.0.0';
    addTearDown(() => NgSettingsAbout.debugVersion = null);
    final ladder = NgBackLadder(onExit: () {});
    await open(tester, NgSettingsCategory.about, ladder: ladder);
    await pressKey(tester, LogicalKeyboardKey.arrowRight);

    await pressKey(tester, LogicalKeyboardKey.arrowDown);
    expect(_focusedLabel(), t.ng.s3.set.about.privacy);
    await pressKey(tester, LogicalKeyboardKey.select);
    expect(find.text(t.ng.s3.set.cat.about), findsWidgets, reason: 'the parent in the pane title');
    expect(find.text(ngSentenceCase(t.about.privacyPolicy)), findsOneWidget, reason: 'the page in the pane title');
    await pressKey(tester, LogicalKeyboardKey.escape);
    expect(_focusedLabel(), t.ng.s3.set.about.privacy);
    expect(ladder.lastRung, NgBackRung.popRoute);
    await pressKey(tester, LogicalKeyboardKey.escape);
    expect(ladder.lastRung, NgBackRung.returnToFirstRegion);
    expect(_focusedLabel(), t.ng.s3.set.cat.about, reason: 'Back from the pane goes to the list');
  });

  testWidgets('Keith settings rows outside the settings page stay as they are', (tester) async {
    await pumpNgTv(
      tester,
      SettingSwitchTile(
        pref: SettingsService.downloadOnWifiOnly,
        icon: Icons.wifi,
        title: t.settings.downloadOnWifiOnly,
      ),
    );
    expect(find.byType(SwitchListTile), findsOneWidget);
  });
}
