import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/ng/core/player/ng_player_model.dart';
import 'package:plezy/ng/tv/kit/ng_buttons.dart' show NgPill;
import 'package:plezy/ng/tv/player/ng_player_osd.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/player_fixtures.dart';
import '../s3c/s3c_board.dart';

Future<(FakePlayerCommands, ValueNotifier<NgPlayerState>)> _pump(
  WidgetTester tester, {
  NgSkipOffer? skip,
  bool playing = true,
}) async {
  final s = avatarState();
  final initial = NgPlayerState(
    title: s.title,
    logoPath: avatarLogo,
    facts: s.facts,
    position: s.position,
    duration: s.duration,
    playing: playing,
    chapters: s.chapters,
    versionLabel: s.versionLabel,
    audio: s.audio,
    subtitles: s.subtitles,
    skip: skip,
  );
  final commands = FakePlayerCommands();
  final state = ValueNotifier<NgPlayerState>(initial);
  commands.state = state;
  await BoardArt.prepare(tester, [avatarArt, avatarLogo]);
  await pumpCanvas(
    tester,
    Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: Colors.black),
        NgPlayerOsd(
          state: state,
          commands: commands,
        ),
      ],
    ),
    canvas: tvCanvas,
  );
  await tester.pump();
  return (commands, state);
}

Future<void> _press(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyDownEvent(key);
  await tester.sendKeyUpEvent(key);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 260));
}

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });

  testWidgets('OK when OSD is hidden pauses playback and shows the controls; Down only shows controls', (tester) async {
    final (commands, _) = await _pump(tester, playing: true);
    expect(find.byKey(const ValueKey('timeline')), findsNothing);

    await _press(tester, LogicalKeyboardKey.select);
    expect(commands.calls, contains('playPause'));
    expect(find.byKey(const ValueKey('timeline')), findsOneWidget);

    // Hide with Back, then Down wakes without toggling play/pause.
    await _press(tester, LogicalKeyboardKey.escape);
    expect(find.byKey(const ValueKey('timeline')), findsNothing);
    commands.calls.clear();

    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(commands.calls, isNot(contains('playPause')));
    expect(find.byKey(const ValueKey('timeline')), findsOneWidget);
  });

  testWidgets('Up from the timeline collapses the OSD to full-screen video (or focuses Skip first, then collapses)', (
    tester,
  ) async {
    await _pump(tester, playing: true);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(find.byKey(const ValueKey('timeline')), findsOneWidget);

    // Up from Play/Pause row moves to timeline; Up again collapses OSD.
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ng-player-timeline');
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(find.byKey(const ValueKey('timeline')), findsNothing);

    // Waking the OSD again lands on Play/Pause, not back on the timeline (avoids accidental scrubbing).
    await _press(tester, LogicalKeyboardKey.arrowDown);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ng-player-play');
  });

  testWidgets('Up from the timeline with a Skip offer focuses Skip first, then Up collapses the OSD', (tester) async {
    await _pump(
      tester,
      playing: true,
      skip: NgSkipOffer(
        kind: NgSkipKind.intro,
        end: const Duration(minutes: 2, seconds: 30),
        shownFrom: Duration.zero,
        shownUntil: const Duration(hours: 2),
      ),
    );
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ng-player-timeline');

    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ng-player-skip');
    expect(find.byKey(const ValueKey('timeline')), findsOneWidget);

    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(find.byKey(const ValueKey('timeline')), findsNothing);
  });

  testWidgets('OK on the timeline toggles play/pause', (tester) async {
    final (commands, _) = await _pump(tester, playing: true);
    await _press(tester, LogicalKeyboardKey.arrowDown);
    await _press(tester, LogicalKeyboardKey.arrowUp);
    expect(FocusManager.instance.primaryFocus?.debugLabel, 'ng-player-timeline');
    commands.calls.clear();

    await _press(tester, LogicalKeyboardKey.select);
    expect(commands.calls, contains('playPause'));
  });

  testWidgets('play/pause state changes never pop up a top Playing/Paused feedback pill', (tester) async {
    final (_, state) = await _pump(tester, playing: false);
    state.value = state.value.copyWith(playing: true);
    await tester.pump();
    expect(find.byKey(const ValueKey('feedback')), findsNothing);
    state.value = state.value.copyWith(playing: false);
    await tester.pump();
    expect(find.byKey(const ValueKey('feedback')), findsNothing);
  });

  testWidgets('Skip intro pill is prominent (44 dp tall)', (tester) async {
    await _pump(
      tester,
      playing: true,
      skip: NgSkipOffer(
        kind: NgSkipKind.intro,
        end: const Duration(minutes: 2, seconds: 30),
        shownFrom: Duration.zero,
        shownUntil: const Duration(hours: 2),
      ),
    );
    final pill = tester.widget<NgPill>(find.byType(NgPill).first);
    expect(pill.height, 44);
  });
}
