import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/ng/core/player/ng_player_model.dart';
import 'package:plezy/ng/tv/player/ng_player_osd.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import 'player_fixtures.dart';
import 's3c_board.dart';

NgPlayerState _state({
  bool prev = false,
  bool next = false,
  bool stop = false,
  bool chapters = true,
  Duration? position,
  Duration skipStep = const Duration(seconds: 10),
}) {
  final s = avatarState();
  return NgPlayerState(
    title: s.title,
    logoPath: avatarLogo,
    facts: 'S2 E4 · Biscuits · 4K',
    position: position ?? s.position,
    duration: s.duration,
    playing: true,
    chapters: chapters ? s.chapters : const [],
    isEpisode: true,
    audio: s.audio,
    subtitles: s.subtitles,
    canPrevious: prev,
    canNext: next,
    canStop: stop,
    skipStep: skipStep,
  );
}

Future<FakePlayerCommands> _pump(WidgetTester tester, NgPlayerState initial, {bool golden = false}) async {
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
    golden: golden,
  );
  await tester.pump();
  await settleArt(tester);
  await tester.pump();
  return commands;
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 250));
}

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });

  testWidgets('player-osd-episode golden: previous, next and stop sit on the transport row', (tester) async {
    await _pump(tester, _state(prev: true, next: true, stop: true), golden: true);
    await _key(tester, LogicalKeyboardKey.select);
    await expectCanvas('s3c-player-osd-episode');
  });

  group('previous, next and stop', () {
    testWidgets('they are not drawn when there is no queue and Stop is off', (tester) async {
      await _pump(tester, _state());
      await _key(tester, LogicalKeyboardKey.select);
      expect(find.byKey(const ValueKey('previous')), findsNothing);
      expect(find.byKey(const ValueKey('next')), findsNothing);
      expect(find.byKey(const ValueKey('stop')), findsNothing);
    });

    testWidgets('Left from Back 10 reaches Previous; OK plays the previous episode', (tester) async {
      final commands = await _pump(tester, _state(prev: true, next: true, stop: true));
      await _key(tester, LogicalKeyboardKey.select); // controls, Play focused
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      expect(focusLabel(), 'ng-player-back10');
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      expect(focusLabel(), 'ng-player-previous');
      await _key(tester, LogicalKeyboardKey.select);
      expect(commands.calls, contains('playPrevious'));
    });

    testWidgets('Right from Forward 30 reaches Next, then Stop', (tester) async {
      final commands = await _pump(tester, _state(prev: true, next: true, stop: true));
      await _key(tester, LogicalKeyboardKey.select);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(focusLabel(), 'ng-player-next');
      await _key(tester, LogicalKeyboardKey.select);
      expect(commands.calls, contains('playNext'));
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(focusLabel(), 'ng-player-stop');
      await _key(tester, LogicalKeyboardKey.select);
      expect(commands.calls, contains('stop'));
    });
  });

  group('media keys', () {
    testWidgets('Next Track and Fast forward step to the next chapter', (tester) async {
      final commands = await _pump(tester, _state(prev: true, next: true));
      await _key(tester, LogicalKeyboardKey.mediaTrackNext);
      // At 1:12:40 the next chapter starts at 1:24:02.
      expect(commands.calls, contains('seekTo ${at(1, 24, 2).inSeconds}'));
      commands.calls.clear();
      await _key(tester, LogicalKeyboardKey.mediaFastForward);
      expect(commands.calls, contains('seekTo ${at(1, 24, 2).inSeconds}'));
    });

    testWidgets('Previous Track and Rewind go to the chapter before when at a chapter start', (tester) async {
      final commands = await _pump(tester, _state());
      await _key(tester, LogicalKeyboardKey.mediaTrackPrevious);
      expect(commands.calls, contains('seekTo ${at(1, 1, 44).inSeconds}'));
      commands.calls.clear();
      await _key(tester, LogicalKeyboardKey.mediaRewind);
      expect(commands.calls, contains('seekTo ${at(1, 1, 44).inSeconds}'));
    });

    testWidgets('without chapters all four keys skip by the configured step and never change episode', (tester) async {
      final commands = await _pump(
        tester,
        _state(prev: true, next: true, chapters: false, skipStep: const Duration(seconds: 15)),
      );
      final from = at(1, 12, 40).inSeconds;
      await _key(tester, LogicalKeyboardKey.mediaTrackNext);
      await _key(tester, LogicalKeyboardKey.mediaFastForward);
      expect(commands.calls.where((c) => c == 'seekTo ${from + 15}').length, 2);
      commands.calls.clear();
      await _key(tester, LogicalKeyboardKey.mediaTrackPrevious);
      await _key(tester, LogicalKeyboardKey.mediaRewind);
      expect(commands.calls.where((c) => c == 'seekTo ${from - 15}').length, 2);
      expect(commands.calls, isNot(contains('playNext')));
      expect(commands.calls, isNot(contains('playPrevious')));
    });

    test('ngPlayerChapterStep', () {
      final chapters = avatarChapters();
      expect(ngPlayerChapterStep(const [], at(0, 5, 0), forward: true), isNull);
      expect(ngPlayerChapterStep(chapters, at(2, 18, 41), forward: true), isNull);
      expect(ngPlayerChapterStep(chapters, at(0, 0, 1), forward: true)!.target, at(0, 13, 5));
      // Under 3 s into a chapter, back goes to the one before.
      expect(ngPlayerChapterStep(chapters, at(0, 13, 7), forward: false)!.target, Duration.zero);
      expect(ngPlayerChapterStep(chapters, at(0, 13, 9), forward: false)!.target, at(0, 13, 5));
      expect(ngPlayerChapterStep(chapters, Duration.zero, forward: false), isNull);
    });
  });
}
