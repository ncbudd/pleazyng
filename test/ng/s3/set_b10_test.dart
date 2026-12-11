import 'dart:async';

import 'package:flutter/material.dart' hide ThemeMode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/connection/connection.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';
import 'package:plezy/ng/tv/settings/ng_settings.dart';
import 'package:plezy/ng/tv/settings/ng_settings_rows.dart';
import 'package:plezy/screens/settings/edit_jellyfin_connection_screen.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/widgets/setting_tile.dart';

import '../../test_helpers/prefs.dart';
import '../harness/ng_tv_harness.dart';
import '../kit/kit_board.dart';
import 'set_harness.dart';

/// Goldens (1200 canvas) and focus checks for the bespoke settings pages built in round B10.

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

/// Opens [category] in the settings page, enters its pane and returns a context inside the pane's navigator.
Future<BuildContext> _openPane(WidgetTester tester, NgSettingsCategory category, {required bool board}) async {
  await tester.pumpWidget(const SizedBox.shrink());
  if (board) {
    await pumpBoard(tester, settingsPage(category), canvas: ngWideCanvas);
    final context = tester.element(find.byKey(ngBoardKey));
    await tester.runAsync(() => precacheImage(const AssetImage('assets/pleazyng.webp'), context));
  } else {
    await pumpNgTv(tester, settingsPage(category));
  }
  final state = tester.state<NgSettingsState>(find.byType(NgSettings));
  state.focusList();
  await tester.pumpAndSettle();
  state.enterPane(category);
  await tester.pumpAndSettle();
  return tester.element(find.byType(SettingNavigationTile).first);
}

void main() {
  setUpAll(loadNgFonts);

  setUp(() async {
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    TvDetectionService.debugSetAppleTVOverride(false);
    UiHooks.tvSettings = ngTvSettings;
    await SettingsService.getInstance();
    NgClock.debugNow = () => DateTime(2026, 12, 10, 21, 2);
  });

  tearDown(() {
    NgClock.debugNow = null;
    UiHooks.tvSettings = null;
    TvDetectionService.debugSetAppleTVOverride(null);
    SettingsService.resetForTesting();
  });

  group('srv-04 edit connection', () {
    final s = t.ng.s3.set.editConnection;
    var removed = 0;

    final connection = JellyfinConnection(
      id: 'srv-1',
      baseUrl: 'http://den.example.test:8096',
      serverName: 'Den',
      serverMachineId: 'machine-1',
      userId: 'user-1',
      userName: 'alex',
      accessToken: 'token-example',
      deviceId: 'device-1',
      createdAt: DateTime.fromMillisecondsSinceEpoch(1000000),
    );

    Future<void> open(WidgetTester tester, {required bool board}) async {
      removed = 0;
      final context = await _openPane(tester, NgSettingsCategory.servers, board: board);
      unawaited(
        ngOpenSettingsPage(
          context,
          (_) => EditJellyfinConnectionScreen(connection: connection, onRemove: () async => removed++),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('golden', (tester) async {
      await open(tester, board: true);
      await expectBoard('srv-04-edit-connection-1200');
    });

    testWidgets('focus: field, Test and save, Cancel, Remove; Remove runs Keith flow', (tester) async {
      await open(tester, board: false);
      expect(find.text(s.address), findsOneWidget);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusedLabel(), s.testAndSave);
      await pressKey(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusedLabel(), t.ng.s3.kit.cancel);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusedLabel(), s.remove);
      await pressKey(tester, LogicalKeyboardKey.select);
      expect(removed, 1);
    });

    testWidgets('Cancel leaves the page', (tester) async {
      await open(tester, board: false);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      await pressKey(tester, LogicalKeyboardKey.arrowRight);
      await pressKey(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text(s.testAndSave), findsNothing);
    });
  });
}
