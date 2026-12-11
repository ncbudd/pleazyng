import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/models/livetv_channel.dart';
import 'package:plezy/models/livetv_program.dart';
import 'package:plezy/widgets/system_clock.dart';
import 'package:plezy/ng/core/livetv/ng_livetv_extras_model.dart';
import 'package:plezy/ng/tv/livetv/ng_show_schedule.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import 's3c_board.dart';

final LiveTvChannel _channel = LiveTvChannel(
  key: 'kpix',
  identifier: 'kpix',
  callSign: 'KPIX',
  title: 'KPIX',
  number: '5',
  serverId: 's1',
);

int _t(int day, int h, int m) => DateTime(2099, 1, day, h, m).millisecondsSinceEpoch ~/ 1000;

LiveTvProgram _p(
  String key,
  int day,
  int h, {
  bool premiere = false,
  String? rule,
  String? guid = 'g',
  bool airing = false,
}) => LiveTvProgram(
  key: key,
  guid: guid,
  title: 'The Daily Show',
  beginsAt: _t(day, h, 0),
  endsAt: airing ? _t(day, h + 1, 0) : _t(day, h, 30),
  premiere: premiere,
  channelIdentifier: 'kpix',
  serverId: 's1',
  subscriptionId: rule,
);

class _Fake extends NgShowScheduleSource {
  _Fake({this.dvr = true, this.series = false, List<LiveTvProgram>? programs})
    : programs =
          programs ??
          [_p('c', 2, 21), _p('a', 1, 20, premiere: true, airing: true), _p('d', 4, 21), _p('b', 1, 23, rule: 'r1')];
  final bool dvr;
  final bool series;
  final log = <String>[];

  @override
  String get title => 'The Daily Show';
  @override
  bool get loading => false;
  @override
  final List<LiveTvProgram> programs;
  @override
  bool get canRecordShow => dvr;
  @override
  bool canRecord(LiveTvProgram program) => dvr;
  @override
  bool isScheduled(LiveTvProgram program) => program.recordingRuleKey != null;
  @override
  LiveTvChannel? channelFor(LiveTvProgram program) => _channel;
  @override
  Future<void> load() async {}
  @override
  Future<void> toggle(BuildContext context, LiveTvProgram program) async => log.add('toggle:${program.key}');
  @override
  bool get seriesRecording => series;
  @override
  Future<void> toggleSeries(BuildContext context) async => log.add('series');
  @override
  Future<void> recordShow(BuildContext context) async => log.add('show');
  @override
  void open(BuildContext context, LiveTvProgram program) => log.add('open:${program.key}');
  @override
  void sheet(BuildContext context, LiveTvProgram program) => log.add('sheet:${program.key}');
}

Future<void> _pump(WidgetTester tester, NgShowScheduleSource source, {bool golden = false}) => pumpCanvas(
  tester,
  NgShowSchedulePage(source: source, clockNow: () => DateTime(2099, 1, 1, 20, 41)),
  canvas: tvCanvas,
  golden: golden,
);

void main() {
  setUpAll(loadNgFonts);

  group('show schedule (liv-04)', () {
    testWidgets('title, subtitle, day headers, showings with switches and the series panel', (tester) async {
      await _pump(tester, _Fake(), golden: true);
      expect(find.text('The Daily Show'), findsOneWidget);
      expect(find.text('Every showing in the next 2 days'), findsOneWidget);
      expect(find.textContaining('KPIX'), findsWidgets);
      expect(find.text('Series recording'), findsOneWidget);
      expect(find.text('Record every new episode'), findsOneWidget);
      expect(find.byType(SystemClock), findsOneWidget);
      expect(find.textContaining('on now'), findsOneWidget);
      expect(find.text('Today'), findsOneWidget);
      expect(find.text('Tomorrow'), findsOneWidget);
      expect(find.text('Sunday'), findsOneWidget);
      final y = [
        for (final k in ['a', 'b', 'c', 'd']) tester.getTopLeft(find.byKey(ValueKey('ng-show-$k'))).dy,
      ];
      expect(y, orderedEquals([...y]..sort()), reason: 'showings run earliest first');
      expect(find.textContaining('New'), findsWidgets);
      expect(find.textContaining('Will record'), findsOneWidget);
      await expectCanvas('s3c-live-show-schedule-1200');
    });

    testWidgets('OK on a showing records it; a scheduled one opens the programme sheet', (tester) async {
      final f = _Fake();
      await _pump(tester, f);
      await tester.tap(find.byKey(const ValueKey('ng-show-a')));
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('ng-show-b')));
      await tester.pump();
      expect(f.log, ['toggle:a', 'open:b']);
    });

    testWidgets('the series switch is Keith\'s Record show', (tester) async {
      final f = _Fake(series: true);
      await _pump(tester, f);
      await tester.tap(find.byKey(const ValueKey('ng-show-record')));
      await tester.pump();
      expect(f.log, ['series']);
    });

    testWidgets('without a DVR there are no switches and no panel; OK does Keith\'s tap', (tester) async {
      final f = _Fake(dvr: false);
      await _pump(tester, f);
      expect(find.text('Series recording'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('ng-show-a')));
      await tester.pump();
      expect(f.log, ['open:a']);
    });

    testWidgets('no showings shows the empty message', (tester) async {
      await _pump(tester, _Fake(programs: []));
      expect(find.text('No program data available'), findsOneWidget);
    });
  });
}
