import 'package:flutter/material.dart' hide ThemeMode;
import 'package:flutter/services.dart';

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/screens/settings/tv_row_organizer_screen.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/settings/ng_settings_rows.dart';
import 'package:plezy/ng/tv/settings/pages/ng_set_home.dart';
import 'package:plezy/ng/tv/settings/pages/ng_set_screen_fit.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';
import 'package:plezy/ng/tv/settings/ng_settings.dart';
import 'package:plezy/models/seerr/seerr_session.dart';
import 'package:plezy/providers/seerr_account_provider.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/supporter/supporter_mode.dart';
import 'package:plezy/services/supporter/supporter_service.dart';
import 'package:plezy/utils/platform_detector.dart';

import '../../test_helpers/prefs.dart';
import '../harness/ng_tv_harness.dart';
import '../kit/kit_board.dart';
import 'set_harness.dart';

/// Goldens (1200 canvas) and focus checks for the bespoke settings sub-pages built in round B9.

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

/// Opens [category], enters the pane and taps [row] (the sub-page's row), then returns the state.
Future<void> _openPage(
  WidgetTester tester,
  NgSettingsCategory category,
  String row, {
  bool board = true,
  SupporterService? supporter,
  SeerrAccountProvider? seerr,
  bool openRow = true,
}) async {
  await tester.pumpWidget(const SizedBox.shrink());
  if (board) {
    await pumpBoard(
      tester,
      settingsPage(category, supporter: supporter, seerr: seerr),
      canvas: ngWideCanvas,
    );
    final context = tester.element(find.byKey(ngBoardKey));
    await tester.runAsync(() => precacheImage(const AssetImage('assets/branding/pleazyng-compact.webp'), context));
  } else {
    await pumpNgTv(tester, settingsPage(category, supporter: supporter, seerr: seerr));
  }
  final state = tester.state<NgSettingsState>(find.byType(NgSettings));
  state.focusList();
  await tester.pumpAndSettle();
  state.enterPane(category);
  await tester.pumpAndSettle();
  if (openRow) {
    await tester.tap(find.text(row));
    await tester.pumpAndSettle();
  }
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

  group('set-07 subtitle style', () {
    final s = t.ng.s3.set.subtitleStyle;

    testWidgets('golden', (tester) async {
      await _openPage(tester, NgSettingsCategory.audio, t.ng.s3.set.audio.subtitleStyle);
      await expectBoard('set-07-subtitle-style-1200');
    });

    testWidgets('focus walks the rows and the size slider saves', (tester) async {
      await _openPage(tester, NgSettingsCategory.audio, t.ng.s3.set.audio.subtitleStyle, board: false);
      expect(_focusedLabel(), s.size);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusedLabel(), s.colour);
      await pressKey(tester, LogicalKeyboardKey.arrowUp);
      final before = SettingsService.instance.read(SettingsService.subtitleFontSize);
      await pressKey(tester, LogicalKeyboardKey.select);
      await pressKey(tester, LogicalKeyboardKey.arrowRight);
      await pressKey(tester, LogicalKeyboardKey.select);
      expect(SettingsService.instance.read(SettingsService.subtitleFontSize), greaterThan(before));
    });
  });

  group('set-24 seerr', () {
    final session = SeerrSession(
      baseUrl: 'https://requests.home.example',
      method: SeerrAuthMethod.jellyfin,
      identifier: 'example-user',
      secret: '',
      cookie: '',
      userId: 1,
      permissions: 0,
      displayName: 'Alex',
      instanceLabel: 'Home requests',
      createdAt: 0,
    );

    testWidgets('golden', (tester) async {
      await _openPage(tester, NgSettingsCategory.services, t.ng.s3.set.services.seerr, seerr: _ConnectedSeerr(session));
      await expectBoard('set-24-seerr-1200');
    });

    testWidgets('shows the instance and the account; Disconnect asks first and then disconnects', (tester) async {
      final account = _ConnectedSeerr(session);
      await _openPage(tester, NgSettingsCategory.services, t.ng.s3.set.services.seerr, board: false, seerr: account);
      expect(find.text('Home requests'), findsOneWidget);
      expect(find.text('https://requests.home.example'), findsOneWidget);
      await tester.tap(find.text(t.common.disconnect));
      await tester.pumpAndSettle();
      expect(account.disconnected, 0, reason: 'asks first');
      expect(find.text(t.seerr.disconnectConfirm), findsOneWidget);
      await tester.tap(find.text(t.common.disconnect).last);
      await tester.pumpAndSettle();
      expect(account.disconnected, 1);
    });
  });

  group('b36 polish', () {
    testWidgets('System has no dead "Updates" row where the build cannot check for updates', (tester) async {
      await _openPage(tester, NgSettingsCategory.system, t.ng.s3.set.system.opensOn, board: false, openRow: false);
      expect(find.text(t.ng.s3.set.system.backupRestore), findsOneWidget);
      expect(find.text(t.settings.updates), findsNothing);
    });

    testWidgets('a long page keeps the focused last row clear of the fade at the foot of the pane', (tester) async {
      await _openPage(tester, NgSettingsCategory.playback, t.ng.s3.set.advanced, board: false);
      for (var i = 0; i < 40; i++) {
        await pressKey(tester, LogicalKeyboardKey.arrowDown);
      }
      await tester.pumpAndSettle();
      final row = FocusManager.instance.primaryFocus!.rect;
      final pane = tester.getRect(find.byType(CustomScrollView).first);
      expect(row.bottom, lessThanOrEqualTo(pane.bottom - 40), reason: 'the 40 dp fade ends where the pane does');
    });
  });

  group('set-29 other players', () {
    Future<void> openPlayers(WidgetTester tester, {bool board = true}) async {
      await SettingsService.instance.write(SettingsService.useExternalPlayer, true);
      await _openPage(tester, NgSettingsCategory.system, t.ng.s3.set.system.otherPlayers, board: board);
    }

    testWidgets('golden', (tester) async {
      await openPlayers(tester);
      await expectBoard('set-29-other-players-1200');
    });

    testWidgets('the switch, the lists and Add custom player are there; the switch hides the lists', (tester) async {
      await openPlayers(tester, board: false);
      expect(find.text(t.externalPlayer.useExternalPlayer), findsOneWidget);
      expect(find.text(t.externalPlayer.customPlayers), findsOneWidget);
      expect(find.text(t.externalPlayer.addCustomPlayer), findsOneWidget);
      await tester.tap(find.text(t.externalPlayer.useExternalPlayer));
      await tester.pumpAndSettle();
      expect(SettingsService.instance.read(SettingsService.useExternalPlayer), isFalse);
      expect(find.text(t.externalPlayer.addCustomPlayer), findsNothing);
    });
  });

  group('set-07 subtitle style, more options', () {
    Future<void> openMore(WidgetTester tester, {bool board = true}) async {
      await _openPage(tester, NgSettingsCategory.audio, t.ng.s3.set.audio.subtitleStyle, board: board);
      await tester.tap(find.text(t.ng.s3.set.subtitleStyle.moreOptions));
      await tester.pumpAndSettle();
    }

    testWidgets('golden', (tester) async {
      await openMore(tester);
      await expectBoard('set-07-subtitle-more-1200');
    });

    testWidgets('every option is there; a switch and a slider save', (tester) async {
      await openMore(tester, board: false);
      final s = t.subtitlingStyling;
      for (final label in [
        s.assOverride,
        s.fontSize,
        s.textColor,
        s.position,
        s.bold,
        s.italic,
        s.borderSize,
        s.borderColor,
        s.backgroundOpacity,
        s.backgroundColor,
      ]) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      await tester.tap(find.text(s.bold));
      await tester.pumpAndSettle();
      expect(SettingsService.instance.read(SettingsService.subtitleBold), isTrue);
    });
  });

  group('set-11 theme', () {
    final supporter = SupporterService.forTesting(availability: SupporterAvailability.free);

    testWidgets('golden', (tester) async {
      await _openPage(tester, NgSettingsCategory.appearance, t.ng.s3.set.appearance.theme, supporter: supporter);
      await expectBoard('set-11-theme-1200');
    });

    testWidgets('focus moves across the cards and OK applies a theme', (tester) async {
      await _openPage(
        tester,
        NgSettingsCategory.appearance,
        t.ng.s3.set.appearance.theme,
        board: false,
        supporter: supporter,
      );
      await pressKey(tester, LogicalKeyboardKey.arrowRight);
      await pressKey(tester, LogicalKeyboardKey.select);
      expect(SettingsService.instance.read(SettingsService.themeMode), isNot(ThemeMode.system));
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusedLabel(), isNotNull);
    });
  });

  group('set-08 rows on Home (organizer)', () {
    var order = ['keep', 'added', 'episodes', 'because', 'collections', 'rated', 'december', 'discovery'];
    final titles = {
      'keep': 'Keep watching',
      'added': 'Just added: movies',
      'episodes': 'New episodes',
      'because': 'Because you watched',
      'collections': 'Collections',
      'rated': 'Highly rated, not seen yet',
      'december': 'For December',
      'discovery': 'Discovery',
    };
    final hero = <String, bool>{'keep': true};
    var removed = <String>[];

    List<TvOrganizerEntry> entries() => [
      for (final key in order)
        TvOrganizerEntry(
          key: key,
          title: titles[key]!,
          actions: [
            TvOrganizerAction(
              label: 'Hero',
              icon: Icons.view_carousel,
              value: hero[key] ?? false,
              onPressed: () async => hero[key] = !(hero[key] ?? false),
            ),
            TvOrganizerAction(
              label: 'Remove',
              icon: Icons.close,
              destructive: true,
              onPressed: () async {
                removed.add(key);
                order = [
                  for (final k in order)
                    if (k != key) k,
                ];
              },
            ),
          ],
        ),
    ];

    Future<void> openOrganizer(WidgetTester tester, {required bool board}) async {
      order = ['keep', 'added', 'episodes', 'because', 'collections', 'rated', 'december', 'discovery'];
      removed = [];
      await _openPage(tester, NgSettingsCategory.home, t.ng.s3.set.home.rowsOnHome, board: board, openRow: false);
      final context = tester.element(find.byType(NgSetHome));
      unawaited(
        ngOpenSettingsPage(
          context,
          (_) => TvRowOrganizerScreen(
            title: t.ng.s3.set.home.rowsOnHome,
            entries: entries,
            onReorder: (keys) async => order = keys,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('golden with a row picked up', (tester) async {
      await openOrganizer(tester, board: true);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      await pressKey(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      await expectBoard('set-08-reorder-rows-1200');
    });

    testWidgets('focus: OK picks up, Down moves, OK drops and saves the order; Right reaches Remove', (tester) async {
      await openOrganizer(tester, board: false);
      await pressKey(tester, LogicalKeyboardKey.select);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      await pressKey(tester, LogicalKeyboardKey.select);
      expect(order.take(2), ['added', 'keep']);
      await pressKey(tester, LogicalKeyboardKey.arrowRight);
      await pressKey(tester, LogicalKeyboardKey.arrowRight);
      await pressKey(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(removed, ['keep']);
    });
  });

  group('set-13 fit the picture', () {
    Future<void> open(WidgetTester tester, {required bool board}) async {
      await _openPage(tester, NgSettingsCategory.appearance, t.ng.s3.set.appearance.fitPicture, board: board);
    }

    testWidgets('golden', (tester) async {
      await SettingsService.instance.write(SettingsService.projectorInsets, ['30', '20', '20', '20']);
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpBoard(tester, const NgScreenFit(), canvas: ngWideCanvas);
      await expectBoard('set-13-screen-fit-1200');
    });

    testWidgets('a stepper changes a side and saves; Back leaves', (tester) async {
      await open(tester, board: false);
      expect(find.text(t.ng.s3.set.screenFit.help), findsOneWidget);
      await pressKey(tester, LogicalKeyboardKey.select);
      await pressKey(tester, LogicalKeyboardKey.arrowRight);
      await pressKey(tester, LogicalKeyboardKey.arrowRight);
      await pressKey(tester, LogicalKeyboardKey.select);
      final saved = SettingsService.instance.read(SettingsService.projectorInsets);
      expect(saved.length, 4);
      expect(saved.any((v) => v != '0'), isTrue);
      await pressKey(tester, LogicalKeyboardKey.escape);
      expect(find.text(t.ng.s3.set.screenFit.help), findsNothing);
    });
  });
}

class _ConnectedSeerr extends SeerrAccountProvider {
  _ConnectedSeerr(this._fake);

  final SeerrSession _fake;
  int disconnected = 0;

  @override
  SeerrSession? get session => _fake;

  @override
  bool get isConnected => true;

  @override
  Future<void> disconnect() async => disconnected++;
}
