import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/ng/tv/player/ng_player_more.dart';
import 'package:plezy/services/sleep_timer_service.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import 'player_fixtures.dart';
import 's3c_board.dart';

class _Host extends StatefulWidget {
  const _Host({required this.config});

  final NgMoreConfig config;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(showNgMoreSheet(context, config: widget.config));
    });
  }

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [playerFrame(avatarArt)]);
}

class _Log {
  final calls = <String>[];
  final autoPlay = ValueNotifier<bool>(true);
  final sleep = SleepTimerService();

  NgMoreConfig config({bool rate = true, bool zoom = true, bool startOnAdvanced = false}) => NgMoreConfig(
    startOnAdvanced: startOnAdvanced,
    title: 'Avatar',
    speed: rate ? 1.0 : null,
    onSpeed: rate ? (r) async => calls.add('speed $r') : null,
    zoom: zoom ? 1.0 : null,
    onZoom: zoom ? (z) => calls.add('zoom $z') : null,
    autoPlayNext: autoPlay,
    onAutoPlayNext: (on) {
      calls.add('autoplay $on');
      autoPlay.value = on;
    },
    sleepTimer: sleep,
    subtitleTiming: '0.0 s',
    openSubtitleTiming: (_) => calls.add('subTiming'),
    audioTiming: '0 ms',
    openAudioTiming: (_) => calls.add('audioTiming'),
    openAdvanced: (_) => calls.add('advanced'),
  );
}

Future<_Log> _pump(
  WidgetTester tester, {
  Size canvas = boardCanvas,
  bool golden = false,
  bool rate = true,
  bool startOnAdvanced = false,
}) async {
  final log = _Log();
  await BoardArt.prepare(tester, [avatarArt]);
  await pumpCanvas(
    tester,
    _Host(
      config: log.config(rate: rate, startOnAdvanced: startOnAdvanced),
    ),
    canvas: canvas,
    golden: golden,
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await settleArt(tester);
  await tester.pump();
  return log;
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump(const Duration(milliseconds: 200));
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });

  group('player More sheet goldens', () {
    testWidgets('player-more', (tester) async {
      await _pump(tester, golden: true);
      await expectCanvas('s3c-player-more');
    });

    testWidgets('player-more-1200', (tester) async {
      await _pump(tester, canvas: tvCanvas, golden: true);
      await expectCanvas('s3c-player-more-1200');
    });
  });

  group('player More sheet', () {
    testWidgets('coming back from All player options, the focus is on that row, not on Playback speed', (tester) async {
      final log = await _pump(tester, startOnAdvanced: true);
      await _press(tester, LogicalKeyboardKey.select);
      expect(log.calls, ['advanced']);
    });

    testWidgets('opens on Playback speed; every group is there', (tester) async {
      await _pump(tester);
      expect(find.text('Playback speed'), findsOneWidget);
      expect(find.text('Sleep timer'), findsOneWidget);
      expect(find.text('Zoom'), findsOneWidget);
      expect(find.text('All player options'), findsOneWidget);
      expect(find.text('Normal'), findsOneWidget);
    });

    testWidgets('speed opens a list, OK picks 1.5x and returns to the menu; Back from a list returns too', (
      tester,
    ) async {
      final log = await _pump(tester);
      await _press(tester, LogicalKeyboardKey.select);
      expect(find.byKey(const ValueKey('ng-more-speed-1.5')), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.escape);
      expect(find.text('Playback speed'), findsOneWidget);
      expect(find.byKey(const ValueKey('ng-more-speed-1.5')), findsNothing);
      await _press(tester, LogicalKeyboardKey.select);
      for (var i = 0; i < 2; i++) {
        await _press(tester, LogicalKeyboardKey.arrowDown);
      }
      await _press(tester, LogicalKeyboardKey.select);
      expect(log.calls, contains('speed 1.5'));
      expect(find.byKey(const ValueKey('ng-more-advanced')), findsOneWidget);
    });

    testWidgets('Sleep timer: 5 minutes arms it and the menu shows it', (tester) async {
      final log = await _pump(tester);
      log.sleep.cancelTimer();
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.select);
      expect(find.byKey(const ValueKey('ng-more-sleep-30')), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.select);
      expect(log.sleep.originalDuration, const Duration(minutes: 5));
      expect(find.byKey(const ValueKey('ng-more-advanced')), findsOneWidget);
      log.sleep.cancelTimer();
    });

    testWidgets('Auto-play next flips the setting', (tester) async {
      final log = await _pump(tester);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.select);
      expect(log.calls, contains('autoplay false'));
    });

    testWidgets('Down to the last row: All player options hands over to Keith\'s sheet', (tester) async {
      final log = await _pump(tester);
      for (var i = 0; i < 8; i++) {
        await _press(tester, LogicalKeyboardKey.arrowDown);
      }
      await _press(tester, LogicalKeyboardKey.select);
      expect(log.calls, contains('advanced'));
    });

    testWidgets('a live stream has no speed row; the menu opens on Sleep timer', (tester) async {
      await _pump(tester, rate: false);
      expect(find.text('Playback speed'), findsNothing);
      expect(find.text('Sleep timer'), findsOneWidget);
    });
  });
}
