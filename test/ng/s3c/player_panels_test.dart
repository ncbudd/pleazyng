import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/player/ng_player_scrim.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/ng/core/player/ng_player_model.dart';
import 'package:plezy/ng/tv/player/ng_player_panels.dart';

import '../kit/kit_board.dart' show loadNgFonts;
import 'player_fixtures.dart';
import 's3c_board.dart';

// --- Audio & subtitles -----------------------------------------------------------------------------------------

/// The playing film; opens the sheet through the real entry point after the first frame.
class _TracksHost extends StatefulWidget {
  const _TracksHost({required this.state, required this.commands});

  final ValueNotifier<NgPlayerState> state;
  final NgPlayerCommands commands;

  @override
  State<_TracksHost> createState() => _TracksHostState();
}

class _TracksHostState extends State<_TracksHost> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(showNgTracksSheet(context, state: widget.state, commands: widget.commands));
    });
  }

  @override
  Widget build(BuildContext context) => Stack(fit: StackFit.expand, children: [playerFrame(avatarArt)]);
}

Future<FakePlayerCommands> _pumpTracks(WidgetTester tester, {Size canvas = boardCanvas, bool golden = false}) async {
  final commands = FakePlayerCommands();
  final state = ValueNotifier<NgPlayerState>(avatarState());
  commands.state = state;
  await BoardArt.prepare(tester, [avatarArt]);
  await pumpCanvas(
    tester,
    _TracksHost(state: state, commands: commands),
    canvas: canvas,
    golden: golden,
  );
  await tester.pump(); // the sheet is pushed
  await tester.pump(const Duration(milliseconds: 400)); // it has slid in
  await settleArt(tester);
  await tester.pump();
  return commands;
}

// --- Up next ---------------------------------------------------------------------------------------------------

Future<FakePlayerCommands> _pumpUpNext(WidgetTester tester, {Size canvas = boardCanvas, bool golden = false}) async {
  final commands = FakePlayerCommands();
  const upNext = NgUpNext(
    heading: 'Next episode · S2 E5',
    title: 'Rainbow',
    length: Duration(minutes: 39),
    quality: '4K',
    stillPath: tedStill,
    secondsLeft: 8,
    totalSeconds: 10,
  );
  await BoardArt.prepare(tester, [tedArt, tedStill]);
  await pumpCanvas(
    tester,
    LayoutBuilder(
      builder: (context, constraints) => Stack(
        fit: StackFit.expand,
        children: [
          playerFrame(tedArt),
          NgUpNextCard.positioned(
            context,
            constraints.biggest,
            NgUpNextCard.commands(upNext: upNext, commands: commands, image: playerArt),
          ),
        ],
      ),
    ),
    canvas: canvas,
    golden: golden,
  );
  await tester.pump();
  await settleArt(tester);
  await tester.pump();
  return commands;
}

// --- Chapter strip ---------------------------------------------------------------------------------------------

class _Strip {
  _Strip(this.commands);

  final FakePlayerCommands commands;
  int closed = 0;
}

Future<_Strip> _pumpStrip(WidgetTester tester, {Size canvas = boardCanvas, bool golden = false}) async {
  final strip = _Strip(FakePlayerCommands());
  final state = ValueNotifier<NgPlayerState>(avatarState());
  strip.commands.state = state;
  await BoardArt.prepare(tester, [avatarArt]);
  await pumpCanvas(
    tester,
    Stack(
      fit: StackFit.expand,
      children: [
        playerFrame(avatarArt),
        // Stands in for the controls' own bottom scrim, which stays up while the strip is open.
        const Positioned(left: 0, right: 0, bottom: 0, height: 300, child: NgFadeScrim(strength: .88, fromTop: false)),
        Positioned.fill(
          child: NgChapterStrip(
            state: state,
            commands: strip.commands,
            onClose: () => strip.closed++,
            image: playerArt,
          ),
        ),
      ],
    ),
    canvas: canvas,
    golden: golden,
  );
  await tester.pump();
  await settleArt(tester);
  await tester.pump();
  return strip;
}

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });

  group('player panel goldens', () {
    testWidgets('player-tracks', (tester) async {
      await _pumpTracks(tester, golden: true);
      await expectCanvas('s3c-player-tracks');
    });

    testWidgets('player-tracks-1200', (tester) async {
      await _pumpTracks(tester, canvas: tvCanvas, golden: true);
      await expectCanvas('s3c-player-tracks-1200');
    });

    testWidgets('player-upnext', (tester) async {
      await _pumpUpNext(tester, golden: true);
      await expectCanvas('s3c-player-upnext');
    });

    testWidgets('player-upnext-1200', (tester) async {
      await _pumpUpNext(tester, canvas: tvCanvas, golden: true);
      await expectCanvas('s3c-player-upnext-1200');
    });

    testWidgets('player-strip', (tester) async {
      await _pumpStrip(tester, golden: true);
      await expectCanvas('s3c-player-strip');
    });

    testWidgets('player-strip-1200', (tester) async {
      await _pumpStrip(tester, canvas: tvCanvas, golden: true);
      await expectCanvas('s3c-player-strip-1200');
    });
  });

  group('Audio & subtitles sheet', () {
    testWidgets('opens on the selected audio track', (tester) async {
      await _pumpTracks(tester);
      expect(find.text('Audio & subtitles'), findsOneWidget);
      expect(find.text('Avatar · 4K copy · changes apply right away'), findsOneWidget);
      expect(find.text('TrueHD Atmos 7.1'), findsOneWidget);
      expect(focusLabel(), 'ng-tracks-audio-a-truehd');
    });

    testWidgets('Right moves to the subtitles list; OK on Español picks it and the sheet stays', (tester) async {
      final commands = await _pumpTracks(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 200));
      expect(focusLabel(), 'ng-tracks-sub-s-en');
      for (var i = 0; i < 2; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(focusLabel(), 'ng-tracks-sub-s-es');
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 200));
      expect(commands.calls, contains('selectSubtitle s-es'));
      expect(find.text('Audio & subtitles'), findsOneWidget);
    });

    testWidgets('the quiet last row, More subtitle options, opens the app track sheet', (tester) async {
      final commands = await _pumpTracks(tester);
      final row = find.text(NgPanelStrings.moreSubtitleOptions);
      expect(row, findsOneWidget);
      // Down from the audio list walks through the fine-tune rows to the last one.
      for (var i = 0; i < 12 && !commands.calls.contains('openSubtitleOptions'); i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.pump(const Duration(milliseconds: 120));
        if (tester.widget<Text>(row).data == NgPanelStrings.moreSubtitleOptions &&
            Focus.of(tester.element(row)).hasFocus) {
          await tester.sendKeyEvent(LogicalKeyboardKey.select);
          await tester.pump(const Duration(milliseconds: 120));
        }
      }
      expect(commands.calls, contains('openSubtitleOptions'));
    });
  });

  group('Up next', () {
    testWidgets('OK plays the next episode; Watch credits dismisses', (tester) async {
      final commands = await _pumpUpNext(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump();
      expect(commands.calls, contains('playNext'));
      await tester.tap(find.text(NgPanelStrings.watchCredits));
      await tester.pump();
      expect(commands.calls, contains('dismissUpNext'));
    });
  });

  group('Chapter strip', () {
    testWidgets('opens on the chapter playing; Right then OK seeks to the next chapter and closes', (tester) async {
      final strip = await _pumpStrip(tester);
      expect(find.text('7 · The Tree of Souls'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.sendKeyEvent(LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 300));
      expect(strip.commands.calls, contains('seekTo ${at(1, 24, 2).inSeconds}'));
      expect(strip.closed, 1);
    });

    testWidgets('Down closes the strip', (tester) async {
      final strip = await _pumpStrip(tester);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump(const Duration(milliseconds: 300));
      expect(strip.closed, 1);
    });
  });
}
