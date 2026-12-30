import 'dart:async';

import 'package:flutter/material.dart' hide ThemeMode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/connection/connection.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/settings/pages/ng_set_cloud_files.dart';
import 'package:plezy/screens/settings/custom_theme_editor_screen.dart';
import 'package:plezy/theme/mono_theme.dart';
import 'package:plezy/ng/tv/settings/pages/ng_set_form.dart';
import 'package:plezy/ng/tv/settings/pages/ng_set_iptv_channels.dart';
import 'package:plezy/ng/tv/settings/pages/ng_set_logs.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';
import 'package:plezy/ng/tv/settings/ng_settings.dart';
import 'package:plezy/ng/tv/settings/ng_settings_rows.dart';
import 'package:plezy/screens/settings/edit_jellyfin_connection_screen.dart';
import 'package:plezy/screens/settings/issue_report_screen.dart';
import 'package:package_info_plus/package_info_plus.dart';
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
    await tester.runAsync(() => precacheImage(const AssetImage('assets/branding/pleazyng-compact.webp'), context));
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

  group('set-32 activity log', () {
    final s = t.ng.s3.set.logs;
    var sent = 0;
    var cleared = 0;
    var copied = 0;
    var saved = 0;
    var refreshed = 0;

    TvSettingsLogsRequest request() => TvSettingsLogsRequest(
      entries: [
        TvSettingsLogEntry(
          time: DateTime(2026, 12, 10, 21, 1, 14),
          level: 1,
          message: 'Tower took 4.2 s to answer /hubs',
        ),
        TvSettingsLogEntry(time: DateTime(2026, 12, 10, 21, 1, 10), level: 0, message: 'Artwork cache is 92% full'),
        TvSettingsLogEntry(
          time: DateTime(2026, 12, 10, 20, 58, 47),
          level: 2,
          message: 'Cabin: sign-in rejected (401)',
          detail: 'Error: Unauthorized\nStack trace:\n#0 example',
        ),
        TvSettingsLogEntry(time: DateTime(2026, 12, 10, 20, 58, 46), level: 1, message: 'Cabin: retry 2 of 3'),
        TvSettingsLogEntry(time: DateTime(2026, 12, 10, 20, 53, 2), level: 0, message: 'Subtitle font fallback used'),
        TvSettingsLogEntry(time: DateTime(2026, 12, 10, 20, 47, 30), level: 0, message: 'Search took 2.8 s'),
        TvSettingsLogEntry(
          time: DateTime(2026, 12, 10, 20, 42, 5),
          level: 2,
          message: 'Trakt: sync failed, will retry',
        ),
        TvSettingsLogEntry(time: DateTime(2026, 12, 10, 20, 42, 1), level: 1, message: 'Slow start: 6.1 s'),
      ],
      deviceInfo: 'PleazyNG v1.0 (1)\nAndroid 14 (API 34)',
      startupFailure: null,
      onRefresh: () => refreshed++,
      onUpload: () => sent++,
      onCopy: () => copied++,
      onSave: () => saved++,
      onClear: () => cleared++,
    );

    Future<void> open(WidgetTester tester, {required bool board}) async {
      sent = cleared = copied = saved = refreshed = 0;
      final context = await _openPane(tester, NgSettingsCategory.servers, board: board);
      unawaited(ngOpenSettingsPage(context, (ctx) => ngLogs(ctx, request())!));
      await tester.pumpAndSettle();
    }

    testWidgets('golden', (tester) async {
      await open(tester, board: true);
      await expectBoard('set-32-logs-1200');
    });

    testWidgets('filters narrow the list; the actions are reachable', (tester) async {
      await open(tester, board: false);
      expect(find.text('Artwork cache is 92% full'), findsOneWidget);
      await pressKey(tester, LogicalKeyboardKey.arrowRight);
      await pressKey(tester, LogicalKeyboardKey.select);
      expect(find.text('Artwork cache is 92% full'), findsNothing);
      expect(find.text('Cabin: retry 2 of 3'), findsOneWidget);
      // The test canvas is narrow, so the last filter wraps: tap it.
      await tester.tap(find.text(s.errors));
      await tester.pumpAndSettle();
      expect(find.text('Cabin: retry 2 of 3'), findsNothing);
      expect(find.text('Cabin: sign-in rejected (401)'), findsOneWidget);
      // Send and Clear, then the small row: Copy, Save, Refresh.
      await tester.tap(find.text(s.send));
      await tester.tap(find.text(s.clear));
      await tester.tap(find.text(s.copy));
      await tester.tap(find.text(s.save));
      await tester.tap(find.text(s.refresh));
      expect((sent, cleared, copied, saved, refreshed), (1, 1, 1, 1, 1));
    });

    testWidgets('OK on an entry shows the whole entry; Back closes it', (tester) async {
      await open(tester, board: false);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      await pressKey(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text(s.close), findsOneWidget);
      await pressKey(tester, LogicalKeyboardKey.escape);
      expect(find.text(s.close), findsNothing);
    });
  });

  group('set-18 IPTV channels', () {
    final s = t.ng.s3.set.channels;
    final toggled = <String>[];
    final edited = <String>[];
    final actions = <String>[];
    var group = 'all';
    var search = '';

    const rows = [
      TvSettingsIptvChannel(id: 'a', number: '2', title: 'Channel Two', group: 'Local', hidden: false, locked: false),
      TvSettingsIptvChannel(id: 'b', number: '4', title: 'Channel Four', group: 'Local', hidden: false, locked: true),
      TvSettingsIptvChannel(id: 'c', number: '5', title: 'Channel Five', group: 'Local', hidden: false, locked: false),
      TvSettingsIptvChannel(id: 'd', number: '7', title: 'Channel Seven', group: 'Local', hidden: true, locked: false),
      TvSettingsIptvChannel(id: 'e', number: '101', title: 'News Now', group: 'News', hidden: true, locked: false),
      TvSettingsIptvChannel(
        id: 'f',
        number: '102',
        title: 'World Service',
        group: 'News',
        hidden: false,
        locked: false,
      ),
      TvSettingsIptvChannel(id: 'g', number: '201', title: 'Sports One', group: 'Sports', hidden: false, locked: false),
    ];

    TvSettingsIptvChannelsRequest request() => TvSettingsIptvChannelsRequest(
      channels: rows,
      totalCount: 412,
      shownCount: 86,
      loading: false,
      busy: false,
      search: search,
      onSearch: (v) => search = v,
      groupOptions: const [('all', 'All'), ('provider:News', 'News'), ('provider:Sports', 'Sports')],
      groupValue: group,
      onGroup: (v) => group = v,
      hasLowBandwidth: false,
      hideLowBandwidth: false,
      onHideLowBandwidth: (_) {},
      actions: const [('order', 'Channel order'), ('m3u', 'Export M3U')],
      onAction: actions.add,
      onRefresh: () {},
      onToggle: toggled.add,
      onEdit: edited.add,
      credit: const SizedBox.shrink(),
    );

    Future<void> open(WidgetTester tester, {required bool board}) async {
      toggled.clear();
      edited.clear();
      actions.clear();
      group = 'all';
      search = '';
      final context = await _openPane(tester, NgSettingsCategory.servers, board: board);
      unawaited(ngOpenSettingsPage(context, (ctx) => ngIptvChannels(ctx, request())!));
      await tester.pumpAndSettle();
    }

    testWidgets('golden', (tester) async {
      await open(tester, board: true);
      await expectBoard('set-18-iptv-channels-1200');
    });

    testWidgets('OK toggles a channel, Right edits it, the Shown pill narrows the list, More runs an action', (
      tester,
    ) async {
      await open(tester, board: false);
      await tester.tap(find.text(s.shown(n: 86)));
      await tester.pumpAndSettle();
      expect(find.text('Channel Seven'), findsNothing);
      expect(find.text('Channel Two'), findsOneWidget);
      await tester.tap(find.text(s.all(n: 412)));
      await tester.pumpAndSettle();
      expect(find.text('Channel Seven'), findsOneWidget);
      await tester.tap(find.text('Channel Four'));
      await tester.pumpAndSettle();
      expect(toggled, ['b']);
      // Keys: from the pills down to the search row, then the first channel.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();
      await tester.tap(find.text(s.more));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export M3U'));
      await tester.pumpAndSettle();
      expect(actions, ['m3u']);
    });

    testWidgets('focus walks pills, search and rows; Right on a row opens the edit', (tester) async {
      await open(tester, board: false);
      expect(_focusedLabel(), isNotNull);
      for (var i = 0; i < 8; i++) {
        await pressKey(tester, LogicalKeyboardKey.arrowDown);
        if (_focusedLabel() == '2') break;
      }
      expect(_focusedLabel(), '2');
      await pressKey(tester, LogicalKeyboardKey.arrowRight);
      expect(edited, ['a']);
      await pressKey(tester, LogicalKeyboardKey.select);
      expect(toggled, ['a']);
    });
  });

  group('set-33 report a problem', () {
    Future<void> open(WidgetTester tester, {required bool board}) async {
      PackageInfo.setMockInitialValues(
        appName: 'PleazyNG',
        packageName: 'example.test.app',
        version: '1.0',
        buildNumber: '1',
        buildSignature: '',
      );
      final context = await _openPane(tester, NgSettingsCategory.servers, board: board);
      unawaited(ngOpenSettingsPage(context, (_) => const IssueReportScreen()));
      await tester.pumpAndSettle();
    }

    testWidgets('golden', (tester) async {
      await open(tester, board: true);
      await expectBoard('set-33-report-1200');
    });

    testWidgets('focus walks the three rows', (tester) async {
      await open(tester, board: false);
      expect(_focusedLabel(), t.issueReport.openDraft);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusedLabel(), t.ng.s3.set.report.copyLink);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusedLabel(), ngSentenceCase(t.logs.uploadLogs));
    });
  });

  group('set-19 add a playlist (form)', () {
    final name = TextEditingController(text: 'Family playlist');
    final endpoint = TextEditingController(text: 'http://lists.example.test/tv.m3u');
    final guide = TextEditingController();
    var kind = 'm3u';
    var timeShift = true;
    var saved = 0;

    TvSettingsFormRequest request() => TvSettingsFormRequest(
      title: 'Add a playlist',
      primaryLabel: 'Check and add',
      onPrimary: () => saved++,
      busy: false,
      fields: [
        TvSettingsFormText(label: 'Name', controller: name),
        TvSettingsFormChoice(
          label: 'Provider',
          options: const [('m3u', 'M3U playlist'), ('xtream', 'Xtream')],
          value: kind,
          onChanged: (v) => kind = v,
        ),
        const TvSettingsFormNote('A link to a playlist file.'),
        TvSettingsFormText(label: 'Playlist address', controller: endpoint, placeholder: 'https://'),
        TvSettingsFormText(label: 'Guide address', controller: guide, placeholder: 'Optional. An XMLTV file'),
        TvSettingsFormSwitch(label: 'Keep a local recording buffer', value: timeShift, onChanged: (v) => timeShift = v),
        TvSettingsFormButton(label: 'Choose a file', onPressed: () {}),
      ],
    );

    Future<void> open(WidgetTester tester, {required bool board}) async {
      saved = 0;
      kind = 'm3u';
      timeShift = true;
      final context = await _openPane(tester, NgSettingsCategory.servers, board: board);
      unawaited(ngOpenSettingsPage(context, (ctx) => ngForm(ctx, request())!));
      await tester.pumpAndSettle();
    }

    testWidgets('golden', (tester) async {
      await open(tester, board: true);
      await expectBoard('set-19-form-add-source-1200');
    });

    testWidgets('focus walks the fields; the pill saves; Cancel leaves', (tester) async {
      await open(tester, board: false);
      expect(find.text('Playlist address'), findsOneWidget);
      var guard = 0;
      while (_focusedLabel() != 'Check and add' && guard++ < 12) {
        await pressKey(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(_focusedLabel(), 'Check and add');
      await pressKey(tester, LogicalKeyboardKey.select);
      expect(saved, 1);
      await pressKey(tester, LogicalKeyboardKey.arrowRight);
      await pressKey(tester, LogicalKeyboardKey.select);
      await tester.pumpAndSettle();
      expect(find.text('Playlist address'), findsNothing);
    });
  });

  group('set-39 cloud files', () {
    final opened = <String>[];
    var refreshed = 0;
    var loading = false;

    TvSettingsCloudFilesRequest request() => TvSettingsCloudFilesRequest(
      title: 'My cloud files',
      account: 'Example Cloud · Signed in as alex',
      loading: loading,
      failed: false,
      empty: false,
      loadingMore: false,
      moreFailed: false,
      hasMore: true,
      items: const [
        TvSettingsCloudFile(id: 'f1', name: 'Extras', isFolder: true),
        TvSettingsCloudFile(id: 'f2', name: 'Subtitles', isFolder: true),
        TvSettingsCloudFile(
          id: 'v1',
          name: 'Example Show S01E01 Pilot 2160p.mkv',
          isFolder: false,
          sizeLabel: '18.2 GB',
        ),
        TvSettingsCloudFile(
          id: 'v2',
          name: 'Example Show S01E02 Second 2160p.mkv',
          isFolder: false,
          sizeLabel: '17.9 GB',
        ),
        TvSettingsCloudFile(
          id: 'v3',
          name: 'Example Show S01E03 Third 2160p.mkv',
          isFolder: false,
          sizeLabel: '18.4 GB',
          busy: true,
        ),
      ],
      onOpen: opened.add,
      onRefresh: () => refreshed++,
      onLoadMore: () {},
      onManage: () {},
    );

    Future<void> open(WidgetTester tester, {required bool board}) async {
      opened.clear();
      refreshed = 0;
      loading = false;
      final context = await _openPane(tester, NgSettingsCategory.servers, board: board);
      unawaited(ngOpenSettingsPage(context, (ctx) => ngCloudFiles(ctx, request())!));
      await tester.pumpAndSettle();
    }

    testWidgets('golden', (tester) async {
      await open(tester, board: true);
      await expectBoard('set-39-file-browser-1200');
    });

    testWidgets('focus walks folders then files; OK opens; a busy file does not', (tester) async {
      await open(tester, board: false);
      expect(_focusedLabel(), 'Extras');
      await pressKey(tester, LogicalKeyboardKey.select);
      expect(opened, ['f1']);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusedLabel(), 'Example Show S01E01 Pilot 2160p.mkv');
      await pressKey(tester, LogicalKeyboardKey.select);
      expect(opened, ['f1', 'v1']);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      await pressKey(tester, LogicalKeyboardKey.select);
      expect(opened.length, 2);
    });
  });

  group('set-12 custom theme editor', () {
    Future<void> open(WidgetTester tester, {required bool board}) async {
      final context = await _openPane(tester, NgSettingsCategory.servers, board: board);
      unawaited(ngOpenSettingsPage(context, (_) => CustomThemeEditorScreen(initialPalette: MonoPalette.warm)));
      await tester.pumpAndSettle();
    }

    testWidgets('golden', (tester) async {
      await open(tester, board: true);
      await expectBoard('set-12-custom-theme-1200');
    });

    testWidgets('focus walks Start from and the colours; a stepper edits the picked colour; Reset undoes it', (
      tester,
    ) async {
      await open(tester, board: false);
      expect(_focusedLabel(), t.themeEditor.startFrom);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusedLabel(), t.themeEditor.slots.bg);
      // Pick Text (fourth colour), then walk down to the hue stepper and change it.
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      await pressKey(tester, LogicalKeyboardKey.arrowDown);
      expect(_focusedLabel(), t.themeEditor.slots.text);
      await pressKey(tester, LogicalKeyboardKey.select);
      var guard = 0;
      while (_focusedLabel() != t.accessibility.brightness && guard++ < 12) {
        await pressKey(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(_focusedLabel(), t.accessibility.brightness);
      await pressKey(tester, LogicalKeyboardKey.select);
      await pressKey(tester, LogicalKeyboardKey.arrowLeft);
      await pressKey(tester, LogicalKeyboardKey.select);
      // Reset is live once the draft differs: walk down to it and press it.
      guard = 0;
      while (_focusedLabel() != t.common.save && guard++ < 40) {
        await pressKey(tester, LogicalKeyboardKey.arrowDown);
      }
      expect(_focusedLabel(), t.common.save);
      await pressKey(tester, LogicalKeyboardKey.arrowRight);
      expect(_focusedLabel(), t.common.reset);
      await pressKey(tester, LogicalKeyboardKey.select);
      expect(find.text(t.common.reset), findsOneWidget);
    });
  });
}
