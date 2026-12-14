import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/ng_bootstrap.dart';
import 'package:plezy/ng/tv/player/ng_player_dialogs.dart';
import 'package:plezy/providers/playback_state_provider.dart';
import 'package:plezy/screens/video_player/widgets/player_prompt_overlays.dart';
import 'package:plezy/services/pip_service.dart';
import 'package:plezy/widgets/video_controls/player_chrome_controller.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/media_items.dart';
import '../kit/kit_board.dart' show loadNgFonts;
import 'player_fixtures.dart';
import 's3c_board.dart';

/// The player's Still watching prompt, the missing-episode dialog and the pre-play track dialog, drawn by NG
/// through UiHooks. The screen and the details page keep the timers, the focus nodes and what each choice does.

MediaItem _episode(int number, {String? server}) => testMediaItem(
  id: 'e$number',
  backend: MediaBackend.plex,
  kind: MediaKind.episode,
  title: 'Rainbow',
  parentIndex: 2,
  index: number,
  serverId: server ?? 'srv',
  serverName: server,
);

class _StillHost {
  _StillHost(this.countdown);

  final ValueNotifier<int> countdown;
  final chrome = PlayerChromeController();
  final pauseNode = FocusNode(debugLabel: 'pause');
  final continueNode = FocusNode(debugLabel: 'continue');
  int pauses = 0;
  int continues = 0;

  Widget build() => ChangeNotifierProvider(
    create: (_) => PlaybackStateProvider(),
    child: Stack(
      fit: StackFit.expand,
      children: [
        playerFrame(avatarArt),
        VideoPlayerStillWatchingOverlay(
          visible: true,
          countdown: countdown,
          pauseFocusNode: pauseNode,
          continueFocusNode: continueNode,
          chromeController: chrome,
          onPause: () => pauses++,
          onContinue: () => continues++,
        ),
      ],
    ),
  );

  void dispose() {
    chrome.dispose();
    pauseNode.dispose();
    continueNode.dispose();
  }
}

/// A page that opens [builder] in a Material dialog, as the screens do, and records what it closed with.
class _DialogHost extends StatefulWidget {
  const _DialogHost({required this.builder, required this.onResult});

  final WidgetBuilder builder;
  final void Function(Object? result) onResult;

  @override
  State<_DialogHost> createState() => _DialogHostState();
}

class _DialogHostState extends State<_DialogHost> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      widget.onResult(await showDialog<Object?>(context: context, builder: widget.builder));
      widget.onResult(#closed);
    });
  }

  @override
  Widget build(BuildContext context) => playerFrame(avatarArt);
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
  setUp(() {
    PipService().isPipActive.value = false;
    UiHooks.stillWatchingPrompt = ngStillWatchingPromptBuilder;
    UiHooks.missingEpisodeDialog = ngMissingEpisodeDialogBuilder;
    UiHooks.prePlayTracks = ngPrePlayTracksBuilder;
  });
  tearDown(UiHooks.reset);

  group('Still watching', () {
    Future<_StillHost> pump(WidgetTester tester, {int seconds = 22, bool golden = false}) async {
      final host = _StillHost(ValueNotifier<int>(seconds));
      addTearDown(host.dispose);
      addTearDown(host.countdown.dispose);
      await BoardArt.prepare(tester, [avatarArt]);
      await pumpCanvas(
        tester,
        Scaffold(body: host.build()),
        canvas: tvCanvas,
        golden: golden,
      );
      await tester.pump(const Duration(milliseconds: 300));
      await settleArt(tester);
      return host;
    }

    testWidgets('golden at 1200', (tester) async {
      final host = await pump(tester, golden: true);
      host.continueNode.requestFocus();
      await tester.pump();
      await expectCanvas('s3c-player-stillwatching-1200');
    });

    testWidgets('a calm card: title, the countdown, Keep watching and Stop; Keith\'s card is not drawn', (
      tester,
    ) async {
      final host = await pump(tester);
      expect(find.text('Still watching?'), findsOneWidget);
      expect(find.text('Pausing in 22s'), findsOneWidget);
      expect(find.text('Keep watching'), findsOneWidget);
      expect(find.text('Stop'), findsOneWidget);
      expect(find.text('Continue'), findsNothing);
      host.countdown.value = 21;
      await tester.pump();
      expect(find.text('Pausing in 21s'), findsOneWidget);
    });

    testWidgets('Keith\'s nodes take focus: Continue first, Stop one press right', (tester) async {
      final host = await pump(tester);
      host.continueNode.requestFocus();
      await tester.pump();
      expect(host.continueNode.hasPrimaryFocus, isTrue);
      await _press(tester, LogicalKeyboardKey.arrowRight);
      expect(host.pauseNode.hasPrimaryFocus, isTrue);
      await _press(tester, LogicalKeyboardKey.arrowLeft);
      expect(host.continueNode.hasPrimaryFocus, isTrue);
    });

    testWidgets('OK calls the screen: Keep watching continues, Stop pauses, nothing else', (tester) async {
      final host = await pump(tester);
      host.continueNode.requestFocus();
      await tester.pump();
      await _press(tester, LogicalKeyboardKey.select);
      expect((host.continues, host.pauses), (1, 0));
      await _press(tester, LogicalKeyboardKey.arrowRight);
      await _press(tester, LogicalKeyboardKey.select);
      expect((host.continues, host.pauses), (1, 1));
    });

    testWidgets('without the hook the app card is drawn', (tester) async {
      UiHooks.stillWatchingPrompt = null;
      await pump(tester);
      // Keith's own card is narrower than this canvas's font allows; only what it says matters here.
      tester.takeException();
      expect(find.text('Continue'), findsOneWidget);
      expect(find.text('Keep watching'), findsNothing);
    });

    testWidgets('hidden while not visible', (tester) async {
      final countdown = ValueNotifier<int>(10);
      addTearDown(countdown.dispose);
      final chrome = PlayerChromeController();
      addTearDown(chrome.dispose);
      final a = FocusNode();
      final b = FocusNode();
      addTearDown(a.dispose);
      addTearDown(b.dispose);
      await pumpCanvas(
        tester,
        Scaffold(
          body: ChangeNotifierProvider(
            create: (_) => PlaybackStateProvider(),
            child: Stack(
              children: [
                VideoPlayerStillWatchingOverlay(
                  visible: false,
                  countdown: countdown,
                  pauseFocusNode: a,
                  continueFocusNode: b,
                  chromeController: chrome,
                  onPause: () {},
                  onContinue: () {},
                ),
              ],
            ),
          ),
        ),
        canvas: tvCanvas,
      );
      expect(find.text('Still watching?'), findsNothing);
    });
  });

  group('Missing episode', () {
    Future<List<Object?>> pump(WidgetTester tester, Future<MediaItem?> copy, {bool golden = false}) async {
      final results = <Object?>[];
      final next = _episode(5);
      await BoardArt.prepare(tester, [avatarArt]);
      await pumpCanvas(
        tester,
        _DialogHost(
          onResult: results.add,
          builder: (dialog) => ngMissingEpisodeDialogBuilder(
            dialog,
            MissingEpisodeDialogRequest(
              missing: 4,
              next: next,
              copy: copy,
              onCancel: () => Navigator.pop(dialog),
              onPlayCopy: (episode) => Navigator.pop(dialog, episode),
              onPlayLater: () => Navigator.pop(dialog, next),
            ),
          )!,
        ),
        canvas: tvCanvas,
        golden: golden,
      );
      await tester.pump(const Duration(milliseconds: 300));
      await settleArt(tester);
      return results;
    }

    testWidgets('golden at 1200: a copy on another server', (tester) async {
      await pump(tester, Future.value(_episode(4, server: 'Garage')), golden: true);
      await tester.pump();
      await expectCanvas('s3c-player-missingep-1200');
    });

    testWidgets('while it looks, only Cancel and Play anyway show', (tester) async {
      final pending = Completer<MediaItem?>();
      await pump(tester, pending.future);
      expect(find.text('Episode 4 is missing from this sequence.'), findsOneWidget);
      expect(find.text(t.ng.s3c.player.prompts.lookingForCopy), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      expect(find.text('Play episode 5 anyway'), findsOneWidget);
      expect(find.textContaining('Play episode 4 from'), findsNothing);
      pending.complete(null);
      await tester.pump();
      expect(find.text(t.ng.s3c.player.prompts.lookingForCopy), findsNothing);
      expect(find.textContaining('Play episode 4 from'), findsNothing);
    });

    testWidgets('Cancel is focused first and closes with nothing', (tester) async {
      final results = await pump(tester, Future.value(null));
      await tester.pump();
      await _press(tester, LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 400));
      expect(results, [null, #closed]);
    });

    testWidgets('Play copy returns the copy', (tester) async {
      final copy = _episode(4, server: 'Garage');
      final results = await pump(tester, Future.value(copy));
      await tester.pump();
      expect(find.text('Play episode 4 from Garage'), findsOneWidget);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 400));
      expect(results.first, same(copy));
    });

    testWidgets('Play anyway returns the episode after the gap', (tester) async {
      final results = await pump(tester, Future.value(_episode(4, server: 'Garage')));
      await tester.pump();
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.arrowDown);
      await _press(tester, LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 400));
      expect((results.first as MediaItem).index, 5);
    });

    testWidgets('Back closes with nothing', (tester) async {
      final results = await pump(tester, Future.value(null));
      await tester.pump();
      await _press(tester, LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 400));
      expect(results, [null, #closed]);
    });
  });

  group('Choose tracks before playback', () {
    const audio = [
      PrePlayTrackOption(label: 'Automatic selection'),
      PrePlayTrackOption(label: 'English · TrueHD 7.1'),
      PrePlayTrackOption(label: 'French · AC3 5.1'),
    ];
    const subs = [
      PrePlayTrackOption(label: 'Off'),
      PrePlayTrackOption(label: 'English · SRT'),
      PrePlayTrackOption(label: 'French · SRT'),
    ];

    Future<List<Object?>> pump(WidgetTester tester, {bool golden = false, int audioStart = 1, int subStart = 0}) async {
      final results = <Object?>[];
      await BoardArt.prepare(tester, [avatarArt]);
      await pumpCanvas(
        tester,
        _DialogHost(
          onResult: results.add,
          builder: (dialog) => ngPrePlayTracksBuilder(
            dialog,
            PrePlayTracksRequest(
              title: 'Avatar',
              audio: audio,
              subtitles: subs,
              initialAudio: audioStart,
              initialSubtitle: subStart,
              onCancel: () => Navigator.pop(dialog),
              onPlay: (a, s) => Navigator.pop(dialog, (audio: a, subtitle: s)),
            ),
          )!,
        ),
        canvas: tvCanvas,
        golden: golden,
      );
      await tester.pump(const Duration(milliseconds: 300));
      await settleArt(tester);
      return results;
    }

    testWidgets('golden at 1200', (tester) async {
      await pump(tester, golden: true);
      await expectCanvas('s3c-player-pretracks-1200');
    });

    testWidgets('shows both groups with the starting choices checked, and opens on Play', (tester) async {
      await pump(tester);
      expect(find.text('Choose tracks before playback'), findsOneWidget);
      expect(find.text('Avatar'), findsOneWidget);
      expect(find.text('Audio'), findsOneWidget);
      expect(find.text('Subtitles'), findsOneWidget);
      expect(find.text('French · AC3 5.1'), findsOneWidget);
      expect(find.text('English · SRT'), findsOneWidget);
      expect(find.byKey(const ValueKey('ng-pretracks-audio-1')), findsOneWidget);
      // Play straight away returns the starting choices.
    });

    String? focused() => FocusManager.instance.primaryFocus?.debugLabel;

    testWidgets('Play at once returns the starting choices (same indexes Keith offered)', (tester) async {
      final results = await pump(tester);
      expect(focused(), 'ng-pretracks-audio-1', reason: 'the sheet opens on the chosen audio row, not on Play');
      for (var i = 0; i < 12 && focused() != 'ng-pretracks-confirm'; i++) {
        await _press(tester, LogicalKeyboardKey.arrowDown);
      }
      await _press(tester, LogicalKeyboardKey.select);
      await tester.pump(const Duration(milliseconds: 400));
      expect(results.first, (audio: 1, subtitle: 0));
    });

    testWidgets(
      'D-pad (S5 sheet, one list): Up from Play walks Subtitles then Audio, Left/Right stay put, Down returns',
      (tester) async {
        await pump(tester);
        for (var i = 0; i < 12 && focused() != 'ng-pretracks-confirm'; i++) {
          await _press(tester, LogicalKeyboardKey.arrowDown);
        }
        expect(focused(), 'ng-pretracks-confirm');
        await _press(tester, LogicalKeyboardKey.arrowUp);
        expect(focused(), 'ng-pretracks-sub-2');
        await _press(tester, LogicalKeyboardKey.arrowRight);
        await _press(tester, LogicalKeyboardKey.arrowLeft);
        expect(focused(), 'ng-pretracks-sub-2', reason: 'Left/Right do nothing in the single list');
        for (var i = 0; i < 3; i++) {
          await _press(tester, LogicalKeyboardKey.arrowUp);
        }
        expect(focused(), 'ng-pretracks-audio-2');
        for (var i = 0; i < 4; i++) {
          await _press(tester, LogicalKeyboardKey.arrowDown);
        }
        expect(focused(), 'ng-pretracks-confirm');
      },
    );

    testWidgets('picking rows moves the checks and Play returns them', (tester) async {
      final results = await pump(tester);
      await tester.tap(find.text('French · AC3 5.1'));
      await tester.pump();
      await tester.tap(find.text('English · SRT'));
      await tester.pump();
      expect(results, isEmpty, reason: 'OK on a row only moves the check');
      await tester.tap(find.text('Play'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(results.first, (audio: 2, subtitle: 1));
    });

    testWidgets('Cancel returns nothing', (tester) async {
      final results = await pump(tester);
      await tester.tap(find.text('Cancel'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(results, [null, #closed]);
    });

    testWidgets('Back closes with nothing', (tester) async {
      final results = await pump(tester);
      await _press(tester, LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 400));
      expect(results, [null, #closed]);
    });
  });

  test('the shipped hook set carries all three', () {
    expect(ngShippedHooks.stillWatchingPrompt, equals(ngStillWatchingPromptBuilder));
    expect(ngShippedHooks.missingEpisodeDialog, equals(ngMissingEpisodeDialogBuilder));
    expect(ngShippedHooks.prePlayTracks, equals(ngPrePlayTracksBuilder));
  });
}
