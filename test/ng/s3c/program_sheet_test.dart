import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/models/livetv_channel.dart';
import 'package:plezy/models/livetv_program.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/livetv/ng_program_sheet.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';
import 'package:plezy/screens/livetv/program_details_sheet.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import 's3c_board.dart';

final DateTime _now = DateTime.now();

int _at(Duration d) => _now.add(d).millisecondsSinceEpoch ~/ 1000;

final LiveTvChannel _channel = LiveTvChannel(
  key: 'kpix',
  identifier: 'kpix',
  callSign: 'KPIX',
  title: 'KPIX CBS',
  number: '5',
  serverId: 's1',
);

/// [fixed]: a programme far in the future at 9:00 PM, so a golden does not move with the day.
LiveTvProgram _program({bool airing = true, bool premiere = true, bool fixed = false}) => LiveTvProgram(
  key: 'daily',
  title: 'The Daily Show',
  beginsAt: fixed
      ? DateTime(2099, 1, 1, 21).millisecondsSinceEpoch ~/ 1000
      : _at(airing ? const Duration(minutes: -10) : const Duration(hours: 2)),
  endsAt: fixed
      ? DateTime(2099, 1, 1, 21, 30).millisecondsSinceEpoch ~/ 1000
      : _at(airing ? const Duration(minutes: 20) : const Duration(hours: 2, minutes: 30)),
  summary: 'The news, taken apart one joke at a time, with a guest from the week\'s biggest story.',
  premiere: premiere,
  channelIdentifier: 'kpix',
  serverId: 's1',
);

class _Calls {
  final log = <String>[];
  bool seriesResult = true;

  ProgramSheetRequest request({
    bool airing = true,
    bool catchup = true,
    bool local = true,
    bool series = true,
    bool dispatcharr = false,
    bool fixed = false,
  }) => ProgramSheetRequest(
    program: _program(airing: airing, fixed: fixed),
    channel: _channel,
    posterUrl: null,
    onTuneChannel: () => log.add('tune'),
    onCatchupProgram: catchup ? () => log.add('catchup') : null,
    onLocalIptvRecordProgram: local
        ? () async {
            log.add('local');
            return true;
          }
        : null,
    onDispatcharrRecordProgram: dispatcharr
        ? () async {
            log.add('dispatcharr');
            return true;
          }
        : null,
    onLocalSeries: series
        ? () async {
            log.add('series');
            return seriesResult;
          }
        : null,
  );
}

Future<void> _open(WidgetTester tester, ProgramSheetRequest request, {bool golden = false}) async {
  await pumpCanvas(
    tester,
    Scaffold(backgroundColor: NgTokens.tv.base, body: const SizedBox.expand()),
    canvas: tvCanvas,
    golden: golden,
  );
  ngProgramSheetPresenter(tester.element(find.byType(Scaffold)), request);
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUpAll(loadNgFonts);
  tearDown(() => UiHooks.programSheet = null);

  group('programme sheet (liv-04)', () {
    testWidgets('lists Keith\'s actions in his order under the title, channel, times and summary', (tester) async {
      await _open(tester, _Calls().request(fixed: true), golden: true);
      expect(find.text('The Daily Show'), findsOneWidget);
      expect(find.textContaining('KPIX'), findsOneWidget);
      expect(find.textContaining('The news, taken apart'), findsOneWidget);
      final labels = ['Watch Channel', 'Watch from start', 'Schedule local recording', 'Record Series'];
      var last = -1.0;
      for (final label in labels) {
        final y = tester.getTopLeft(find.text(label)).dy;
        expect(y, greaterThan(last), reason: label);
        last = y;
      }
      await expectCanvas('s3c-live-program-sheet-1200');
    });

    testWidgets('an airing programme shows LIVE and Play', (tester) async {
      await _open(tester, _Calls().request());
      expect(find.text('LIVE'), findsOneWidget);
      expect(find.text('Play'), findsOneWidget);
    });

    testWidgets('a programme that is not on yet offers Watch Channel', (tester) async {
      await _open(tester, _Calls().request(airing: false, catchup: false, local: false, series: false));
      expect(find.text('Watch Channel'), findsOneWidget);
      expect(find.text('Play'), findsNothing);
      expect(find.text('LIVE'), findsNothing);
    });

    testWidgets('OK on Play tunes and closes the sheet', (tester) async {
      final calls = _Calls();
      await _open(tester, calls.request());
      await tester.tap(find.text('Play'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(calls.log, ['tune']);
      expect(find.text('Watch from start'), findsNothing);
    });

    testWidgets('a recording action closes the sheet only when Keith\'s call scheduled it', (tester) async {
      final calls = _Calls()..seriesResult = false;
      await _open(tester, calls.request());
      await tester.tap(find.text('Record Series'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(calls.log, ['series']);
      expect(find.text('Record Series'), findsOneWidget, reason: 'a failed schedule leaves the sheet for another try');
      calls.seriesResult = true;
      await tester.tap(find.text('Record Series'));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      expect(calls.log, ['series', 'series']);
      expect(find.text('Record Series'), findsNothing);
    });

    testWidgets('the Dispatcharr and on-device recordings are offered for a future airing only', (tester) async {
      final calls = _Calls();
      await _open(tester, calls.request(airing: false, dispatcharr: true));
      expect(find.textContaining('Dispatcharr'), findsOneWidget);
      expect(find.text('Schedule local recording'), findsOneWidget);
    });

    testWidgets('Keith\'s sheet hands over to the front end through UiHooks.programSheet', (tester) async {
      ProgramSheetRequest? seen;
      UiHooks.programSheet = (context, request) {
        seen = request;
        return true;
      };
      await pumpCanvas(tester, const Scaffold(body: SizedBox.expand()), canvas: tvCanvas);
      showProgramDetailsSheet(
        tester.element(find.byType(Scaffold)),
        program: _program(),
        channel: _channel,
        posterUrl: 'p',
        onTuneChannel: () {},
      );
      await tester.pump();
      expect(seen, isNotNull);
      expect(seen!.program.title, 'The Daily Show');
      expect(seen!.channel, _channel);
      expect(seen!.posterUrl, 'p');
    });
  });
}
