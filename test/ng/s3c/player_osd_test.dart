import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/ng/core/player/ng_player_model.dart';
import 'package:plezy/ng/tv/player/ng_player_osd.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import 'player_fixtures.dart';
import 's3c_board.dart';

NgPlayerState _osdState({Duration? position, NgSkipOffer? skip, String? notice}) {
  final s = avatarState();
  return NgPlayerState(
    title: s.title,
    logoPath: avatarLogo,
    facts: s.facts,
    position: position ?? s.position,
    duration: s.duration,
    playing: false,
    chapters: s.chapters,
    versionLabel: s.versionLabel,
    audio: s.audio,
    subtitles: s.subtitles,
    skip: skip,
    notice: notice,
  );
}

Future<(FakePlayerCommands, ValueNotifier<NgPlayerState>)> _pumpOsd(
  WidgetTester tester,
  NgPlayerState initial, {
  Size canvas = boardCanvas,
  bool golden = false,
}) async {
  final commands = FakePlayerCommands();
  final state = ValueNotifier<NgPlayerState>(initial);
  commands.state = state;
  await BoardArt.prepare(tester, [avatarArt, avatarLogo]);
  await pumpCanvas(
    tester,
    Stack(
      fit: StackFit.expand,
      children: [
        playerFrame(avatarArt),
        NgPlayerOsd(
          state: state,
          commands: commands,
          image: (context, path) => Image(image: BoardArt.resolve(path)!, fit: BoxFit.contain),
          now: () => DateTime(2026, 12, 10, 20, 58),
        ),
      ],
    ),
    canvas: canvas,
    golden: golden,
  );
  await tester.pump();
  await settleArt(tester);
  await tester.pump();
  return (commands, state);
}

Future<void> _key(
  WidgetTester tester,
  LogicalKeyboardKey key, {
  Duration settle = const Duration(milliseconds: 300),
}) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
  await tester.pump(settle);
}

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });

  group('player overlay goldens', () {
    for (final (canvas, suffix) in [(boardCanvas, ''), (tvCanvas, '-1200')]) {
      testWidgets('player-osd$suffix', (tester) async {
        await _pumpOsd(tester, _osdState(), canvas: canvas, golden: true);
        await _key(tester, LogicalKeyboardKey.select);
        await expectCanvas('s3c-player-osd$suffix');
      });

      testWidgets('player-seek$suffix', (tester) async {
        await _pumpOsd(tester, _osdState(), canvas: canvas, golden: true);
        for (var i = 0; i < 3; i++) {
          await _key(tester, LogicalKeyboardKey.arrowRight, settle: const Duration(milliseconds: 100));
        }
        await expectCanvas('s3c-player-seek$suffix');
      });

      testWidgets('player-skip$suffix', (tester) async {
        await _pumpOsd(
          tester,
          _osdState(
            position: const Duration(minutes: 1, seconds: 12),
            skip: const NgSkipOffer(
              kind: NgSkipKind.intro,
              end: Duration(minutes: 2, seconds: 30),
              shownFrom: Duration(seconds: 50),
              shownUntil: Duration(minutes: 1, seconds: 50),
            ),
          ),
          canvas: canvas,
          golden: true,
        );
        await expectCanvas('s3c-player-skip$suffix');
      });

      testWidgets('player-feedback$suffix', (tester) async {
        await _pumpOsd(tester, _osdState(notice: 'Weak connection'), canvas: canvas, golden: true);
        await _key(tester, LogicalKeyboardKey.mediaPlayPause, settle: const Duration(milliseconds: 200));
        await expectCanvas('s3c-player-feedback$suffix');
      });
    }
  });

  group('player overlay behaviour', () {
    testWidgets('OK shows the controls with Play focused; OK again plays', (tester) async {
      final (commands, _) = await _pumpOsd(tester, _osdState());
      await _key(tester, LogicalKeyboardKey.select);
      expect(find.text(NgPlayerStrings.audioAndSubtitles), findsOneWidget);
      expect(focusLabel(), 'ng-player-play');
      await _key(tester, LogicalKeyboardKey.select);
      expect(commands.calls, contains('playPause'));
    });

    testWidgets('the controls hide after 5 s without a key', (tester) async {
      await _pumpOsd(tester, _osdState());
      await _key(tester, LogicalKeyboardKey.select);
      expect(find.text(NgPlayerStrings.audioAndSubtitles), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await tester.pump(const Duration(milliseconds: 500));
      expect(find.text(NgPlayerStrings.audioAndSubtitles), findsNothing);
    });

    testWidgets('Right twice while hidden, then OK, seeks 20 s ahead', (tester) async {
      final (commands, state) = await _pumpOsd(tester, _osdState());
      final from = state.value.position;
      await _key(tester, LogicalKeyboardKey.arrowRight, settle: const Duration(milliseconds: 100));
      await _key(tester, LogicalKeyboardKey.arrowRight, settle: const Duration(milliseconds: 100));
      await _key(tester, LogicalKeyboardKey.select);
      expect(commands.calls, contains('seekTo ${(from + const Duration(seconds: 20)).inSeconds}'));
    });

    testWidgets('Back while seeking returns without seeking', (tester) async {
      final (commands, _) = await _pumpOsd(tester, _osdState());
      await _key(tester, LogicalKeyboardKey.arrowRight, settle: const Duration(milliseconds: 100));
      await _key(tester, LogicalKeyboardKey.escape);
      await tester.pump(const Duration(seconds: 2));
      expect(commands.calls.where((c) => c.startsWith('seekTo')), isEmpty);
      expect(commands.calls, isNot(contains('exit')));
    });

    testWidgets('Back while hidden leaves the player', (tester) async {
      final (commands, _) = await _pumpOsd(tester, _osdState());
      await _key(tester, LogicalKeyboardKey.escape);
      expect(commands.calls, contains('exit'));
    });

    testWidgets('the skip pill takes focus; OK skips', (tester) async {
      final (commands, _) = await _pumpOsd(
        tester,
        _osdState(
          position: const Duration(minutes: 1),
          skip: const NgSkipOffer(
            kind: NgSkipKind.intro,
            end: Duration(minutes: 2),
            shownFrom: Duration(seconds: 50),
            shownUntil: Duration(minutes: 1, seconds: 50),
          ),
        ),
      );
      expect(find.text(NgPlayerStrings.skipIntro), findsOneWidget);
      await _key(tester, LogicalKeyboardKey.select);
      expect(commands.calls, contains('skip'));
    });
  });
}
