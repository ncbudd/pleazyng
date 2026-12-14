import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/player/ng_play_next_prompt.dart';
import 'package:plezy/providers/playback_state_provider.dart';
import 'package:plezy/screens/video_player/widgets/player_prompt_overlays.dart';
import 'package:plezy/services/pip_service.dart';
import 'package:plezy/widgets/video_controls/player_chrome_controller.dart';
import 'package:provider/provider.dart';

import '../../test_helpers/media_items.dart';
import '../kit/kit_board.dart' show loadNgFonts;

/// The player screen's Play next prompt, drawn by the NG Up Next card through UiHooks.playNextPrompt. The screen
/// keeps the countdown, the focus nodes and what Cancel and Play next do.
void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });
  setUp(() {
    PipService().isPipActive.value = false;
    UiHooks.playNextPrompt = ngPlayNextPromptBuilder;
  });
  tearDown(UiHooks.reset);

  Future<({int cancels, int plays})> Function() pump(WidgetTester tester, ValueNotifier<int> countdown) {
    var cancels = 0;
    var plays = 0;
    final chrome = PlayerChromeController();
    final cancelNode = FocusNode(debugLabel: 'cancel');
    final playNode = FocusNode(debugLabel: 'play');
    addTearDown(chrome.dispose);
    addTearDown(cancelNode.dispose);
    addTearDown(playNode.dispose);
    tester.view.physicalSize = const Size(1200, 675);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final shown = tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => PlaybackStateProvider(),
        child: MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                VideoPlayerPlayNextOverlay(
                  visible: true,
                  nextEpisode: testMediaItem(
                    id: 'e5',
                    backend: MediaBackend.plex,
                    kind: MediaKind.episode,
                    title: 'Rainbow',
                    parentIndex: 2,
                    index: 5,
                    durationMs: 39 * 60 * 1000,
                  ),
                  autoPlayCountdown: countdown,
                  cancelFocusNode: cancelNode,
                  confirmFocusNode: playNode,
                  chromeController: chrome,
                  onCancel: () => cancels++,
                  onPlayNext: () => plays++,
                ),
              ],
            ),
          ),
        ),
      ),
    );
    return () async {
      await shown;
      return (cancels: cancels, plays: plays);
    };
  }

  testWidgets('the card shows the next episode, a countdown pill and Watch credits', (tester) async {
    final countdown = ValueNotifier<int>(4);
    addTearDown(countdown.dispose);
    final result = pump(tester, countdown);
    await result();
    await tester.pump();
    expect(find.text('Next episode · S2 E5'), findsOneWidget);
    expect(find.text('Rainbow'), findsOneWidget);
    expect(find.text('Play in 4 s'), findsOneWidget);
    expect(find.text('Watch credits'), findsOneWidget);
    // Keith's own card is not drawn.
    expect(find.text('Cancel'), findsNothing);
    countdown.value = 3;
    await tester.pump();
    expect(find.text('Play in 3 s'), findsOneWidget);
  });

  testWidgets('OK on the pills calls the screen: Play next and Cancel', (tester) async {
    final countdown = ValueNotifier<int>(4);
    addTearDown(countdown.dispose);
    final result = pump(tester, countdown);
    await result();
    await tester.pump();
    await tester.tap(find.text('Play in 4 s'));
    await tester.pump();
    await tester.tap(find.text('Watch credits'));
    await tester.pump();
    final counts = await result();
    expect(counts.plays, 1);
    expect(counts.cancels, 1);
  });

  testWidgets('no countdown (auto-play off): the pill says Play next', (tester) async {
    final countdown = ValueNotifier<int>(-1);
    addTearDown(countdown.dispose);
    final result = pump(tester, countdown);
    await result();
    await tester.pump();
    expect(find.text(t.ng.s3c.player.panels.playNext), findsOneWidget);
    expect(find.textContaining('Play in'), findsNothing);
  });

  testWidgets('without the hook the app card is drawn', (tester) async {
    UiHooks.playNextPrompt = null;
    final countdown = ValueNotifier<int>(4);
    addTearDown(countdown.dispose);
    final result = pump(tester, countdown);
    await result();
    await tester.pump();
    expect(find.text('Cancel'), findsOneWidget);
    expect(find.text('Watch credits'), findsNothing);
  });
}
