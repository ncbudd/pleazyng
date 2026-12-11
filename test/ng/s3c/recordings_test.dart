import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/core/livetv/ng_livetv_model.dart';
import 'package:plezy/ng/core/livetv/ng_recordings_model.dart';
import 'package:plezy/ng/tv/livetv/ng_livetv_screen.dart';
import 'package:plezy/ng/tv/livetv/ng_recordings.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';

import '../b7/livetv_test.dart' show FakeActions, FakeLive, FakeOnNow;
import '../kit/kit_board.dart' show loadNgFonts;
import 's3c_board.dart';

const _a = 'art:kit-gravity-2013-poster.jpg';
const _b = 'art:kit-coraline-2009-poster.jpg';
const _c = 'art:kit-avatar-2009-backdrop.jpg';

NgRecItem _rec(
  String id,
  String title,
  String meta, {
  String? size,
  bool now = false,
  bool problem = false,
  String? art,
  NgRecAction? primary = NgRecAction.play,
  List<NgRecAction> actions = const [NgRecAction.play, NgRecAction.delete],
  NgRecKind kind = NgRecKind.localRecording,
  NgRecChip chip = NgRecChip.recorded,
  List<NgRecItem> children = const [],
}) => NgRecItem(
  id: id,
  kind: kind,
  chip: chip,
  title: title,
  meta: meta,
  ref: id,
  size: size,
  recordingNow: now,
  problem: problem,
  artPath: art,
  artServerId: art == null ? null : 's1',
  primary: primary,
  actions: actions,
  children: children,
);

class FakeRecordings extends NgRecordingsSource {
  FakeRecordings({Map<NgRecChip, List<NgRecItem>>? items, this.error, this.noticeText}) : _items = items ?? _board();

  final Map<NgRecChip, List<NgRecItem>> _items;
  final String? error;
  final String? noticeText;
  final calls = <String>[];
  int reloads = 0;

  static Map<NgRecChip, List<NgRecItem>> _board() {
    final deck = [
      _rec('deck3', 'Below Deck', 'Monday · 42 min', size: '1.6 GB', art: _c),
      _rec('deck2', 'Below Deck', 'Sunday · 42 min', size: '1.6 GB', art: _c),
      _rec('deck1', 'Below Deck', 'Saturday · 42 min', size: '1.6 GB', art: _c),
    ];
    return {
      NgRecChip.recorded: [
        _rec(
          'snf',
          'Sunday Night Football',
          'Recording until 11:30 PM',
          now: true,
          art: _a,
          primary: NgRecAction.extend,
          actions: const [NgRecAction.extend],
        ),
        _rec('daily', 'The Daily Show', 'Yesterday · 30 min', size: '1.1 GB', art: _a),
        _rec(
          'group:below deck',
          'Below Deck',
          '3 episodes · newest Monday',
          size: '4.8 GB',
          art: _c,
          kind: NgRecKind.group,
          primary: null,
          actions: const [],
          children: deck,
        ),
        _rec('nature', 'Nature: Coasts', 'Sunday · 58 min', size: '2.2 GB', art: _c),
        _rec('perf', 'Great Performances', '2 Dec · 1 h 54 min', size: '4.0 GB', art: _b),
      ],
      NgRecChip.comingUp: [
        _rec(
          'soon',
          'Late Show',
          'Tomorrow · 11:35 PM · 1 h',
          kind: NgRecKind.localSchedule,
          chip: NgRecChip.comingUp,
          primary: NgRecAction.cancel,
          actions: const [NgRecAction.cancel],
        ),
      ],
      NgRecChip.series: [
        _rec(
          'rule',
          'Below Deck',
          'Record Series · New episodes',
          kind: NgRecKind.serverRule,
          chip: NgRecChip.series,
          primary: null,
          actions: const [NgRecAction.editRule, NgRecAction.deleteRule],
        ),
      ],
      NgRecChip.problems: [
        _rec(
          'bad',
          'Local News',
          'Yesterday · Interrupted',
          problem: true,
          chip: NgRecChip.problems,
          actions: const [NgRecAction.delete],
          primary: null,
        ),
      ],
    };
  }

  @override
  bool get loading => false;
  @override
  String? get message => error;
  @override
  String? get notice => noticeText;
  @override
  List<NgRecItem> items(NgRecChip chip) => _items[chip] ?? const [];
  @override
  Future<void> reload() async => reloads++;
  @override
  Future<void> run(BuildContext context, NgRecItem item, NgRecAction action) async =>
      calls.add('${action.name}:${item.id}');
  @override
  String label(NgRecItem item, NgRecAction action) => switch (action) {
    NgRecAction.play => 'Play',
    NgRecAction.delete => 'Delete',
    NgRecAction.extend => 'Extend',
    NgRecAction.cancel => 'Cancel recording',
    NgRecAction.editRule => 'Edit rule',
    NgRecAction.deleteRule => 'Delete rule',
    _ => action.name,
  };
}

class _RecActions extends FakeActions {
  _RecActions(this.source);

  final FakeRecordings source;

  @override
  Widget? recordings(BuildContext context, VoidCallback focusTabs, FocusNode hostNode) =>
      NgRecordings(source: source, onUp: focusTabs, hostNode: hostNode, refreshEvery: const Duration(hours: 1));
}

Future<void> _pump(WidgetTester tester, FakeRecordings source, {bool golden = false}) async {
  ngLtvClock = () => DateTime(2026, 12, 11, 21, 12);
  addTearDown(() => ngLtvClock = DateTime.now);
  await BoardArt.prepare(tester, [_a, _b, _c]);
  final tokens = NgTokens.tv;
  await pumpCanvas(
    tester,
    ColoredBox(
      color: tokens.base,
      child: Padding(
        padding: EdgeInsets.only(left: tokens.railRestWidth),
        child: NgLiveTvScreen(
          source: FakeLive(),
          onNowSource: FakeOnNow(),
          actions: _RecActions(source),
          showClock: false,
          initialTab: NgLtvTab.recordings,
        ),
      ),
    ),
    canvas: tvCanvas,
    golden: golden,
  );
  await tester.pump();
  await settleArt(tester);
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey k) async {
  await tester.sendKeyEvent(k);
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _chip(WidgetTester tester, NgRecChip chip) async {
  await tester.tap(find.byKey(ValueKey('ng-rec-chip-${chip.name}')));
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _toFirstRow(WidgetTester tester) async {
  // Tabs -> chips -> first row.
  await _key(tester, LogicalKeyboardKey.arrowDown);
  await _key(tester, LogicalKeyboardKey.arrowDown);
}

void main() {
  setUpAll(loadNgFonts);

  group('Recordings tab (liv-03)', () {
    testWidgets('shows the chips with counts and the rows of the board', (tester) async {
      await _pump(tester, FakeRecordings(), golden: true);
      for (final label in ['Recorded 5', 'Coming up 1', 'Series 1', 'Problems 1']) {
        expect(find.text(label), findsOneWidget, reason: label);
      }
      expect(find.text('Sunday Night Football'), findsOneWidget);
      expect(find.text('Recording'), findsOneWidget);
      expect(find.text('1.1 GB'), findsOneWidget);
      expect(find.text('3 episodes · newest Monday'), findsOneWidget);
      expect(find.text('plays, or opens a group'), findsOneWidget);
      await _toFirstRow(tester);
      await expectCanvas('s3c-live-recordings-1200');
    });

    testWidgets('OK plays a recording; OK on a group opens it and Back returns', (tester) async {
      final source = FakeRecordings();
      await _pump(tester, source);
      await _toFirstRow(tester);
      await _key(tester, LogicalKeyboardKey.arrowDown); // The Daily Show
      await _key(tester, LogicalKeyboardKey.select);
      expect(source.calls, ['play:daily']);
      await _key(tester, LogicalKeyboardKey.arrowDown); // the Below Deck group
      await _key(tester, LogicalKeyboardKey.select);
      expect(source.calls.length, 1, reason: 'a group opens, it does not act');
      expect(find.text('Saturday · 42 min'), findsOneWidget);
      expect(find.text('Recorded 5'), findsNothing);
      await _key(tester, LogicalKeyboardKey.escape);
      expect(find.text('Recorded 5'), findsOneWidget);
    });

    testWidgets('Right opens the row menu with every Keith action; picking one runs it', (tester) async {
      final source = FakeRecordings();
      await _pump(tester, source);
      await _toFirstRow(tester);
      await _key(tester, LogicalKeyboardKey.arrowDown); // The Daily Show
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(find.text('Play'), findsOneWidget);
      expect(find.text('Delete'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(source.calls, ['delete:daily']);
    });

    testWidgets('chips switch the list; a row without a main action opens its menu on OK', (tester) async {
      final source = FakeRecordings();
      await _pump(tester, source);
      await _chip(tester, NgRecChip.series);
      expect(find.text('Record Series · New episodes'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('ng-rec-rule')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Edit rule'), findsOneWidget);
      expect(find.text('Delete rule'), findsOneWidget);
    });

    testWidgets('problems draw in the error colour with the reason', (tester) async {
      await _pump(tester, FakeRecordings());
      await _chip(tester, NgRecChip.problems);
      expect(find.text('Local News'), findsOneWidget);
      expect(find.text('Yesterday · Interrupted'), findsOneWidget);
    });

    testWidgets('Up from the chips returns to the tabs', (tester) async {
      await _pump(tester, FakeRecordings());
      await _key(tester, LogicalKeyboardKey.arrowDown);
      await _key(tester, LogicalKeyboardKey.arrowUp);
      final recordingsTab = find.text('Recordings');
      expect(recordingsTab, findsOneWidget);
      expect(find.text('Recorded 5'), findsOneWidget);
    });

    testWidgets('a message replaces the list', (tester) async {
      await _pump(tester, FakeRecordings(error: 'DVR settings need an admin account.'));
      expect(find.text('DVR settings need an admin account.'), findsOneWidget);
    });

    testWidgets('an empty account says nothing is scheduled', (tester) async {
      await _pump(tester, FakeRecordings(items: {for (final c in NgRecChip.values) c: const []}));
      expect(find.text('Nothing scheduled to record'), findsOneWidget);
    });
  });
}
