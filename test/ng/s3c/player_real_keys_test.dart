import 'dart:async';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:provider/provider.dart';

import 'package:plezy/database/app_database.dart';
import 'package:plezy/focus/input_mode_tracker.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/ng/core/player/ng_player_model.dart' show NgUpNext;
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/kit/ng_overlays.dart';
import 'package:plezy/ng/tv/kit/ng_rows.dart';
import 'package:plezy/ng/tv/player/ng_player_adapter.dart';
import 'package:plezy/ng/tv/player/ng_player_more.dart';
import 'package:plezy/ng/tv/player/ng_player_osd.dart';
import 'package:plezy/ng/tv/player/ng_player_panels.dart';
import 'package:plezy/providers/playback_state_provider.dart';
import 'package:plezy/services/keyboard_shortcuts_service.dart';
import 'package:plezy/services/settings_service.dart';
import 'package:plezy/services/video_volume_controller.dart';
import 'package:plezy/utils/platform_detector.dart';
import 'package:plezy/watch_together/providers/watch_together_provider.dart';
import 'package:plezy/widgets/video_controls/player_chrome_controller.dart';
import 'package:plezy/widgets/video_controls/video_controls.dart';
import 'package:plezy/widgets/video_controls/widgets/player_toast_indicator.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';
import '../../test_helpers/theme.dart';
import '../kit/kit_board.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadNgFonts);

  late _TogglePlayer player;
  late PlayerChromeController chrome;
  late PlayerToastController toast;
  late VideoVolumeController volume;
  late PlaybackStateProvider playbackState;
  late WatchTogetherProvider watchTogether;
  late AppDatabase database;
  late ValueNotifier<bool> hasFirstFrame;
  late SettingsService settings;
  late FocusNode screenFocusNode;

  setUp(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await initializeDateFormatting('en');
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    settings = await SettingsService.getInstance();
    final shortcuts = await KeyboardShortcutsService.getInstance();
    addTearDown(shortcuts.dispose);
    TvDetectionService.debugSetAppleTVOverride(false);
    database = AppDatabase.forTesting(NativeDatabase.memory());
    player = _TogglePlayer();
    chrome = PlayerChromeController(initiallyVisible: false);
    toast = PlayerToastController();
    volume = VideoVolumeController(player: player, settings: settings, initialVolume: 100);
    playbackState = PlaybackStateProvider();
    watchTogether = WatchTogetherProvider();
    hasFirstFrame = ValueNotifier<bool>(true);
    screenFocusNode = FocusNode(debugLabel: 'VideoPlayerScreen');
    UiHooks.playerControls = ngPlayerControlsBuilder;
  });

  tearDown(() async {
    UiHooks.playerControls = null;
    TvDetectionService.debugSetAppleTVOverride(null);
    hasFirstFrame.dispose();
    screenFocusNode.dispose();
    volume.dispose();
    playbackState.dispose();
    watchTogether.dispose();
    chrome.dispose();
    toast.dispose();
    await player.close();
    await database.close();
  });

  Widget shell(Widget child) => InputModeTracker(
    child: MultiProvider(
      providers: [
        Provider<AppDatabase>.value(value: database),
        ChangeNotifierProvider<PlaybackStateProvider>.value(value: playbackState),
        ChangeNotifierProvider<WatchTogetherProvider>.value(value: watchTogether),
      ],
      child: MaterialApp(
        theme: ThemeData(extensions: const [testMonoTokens]),
        home: Scaffold(
          body: SizedBox(
            width: 1280,
            height: 720,
            child: Focus(
              focusNode: screenFocusNode,
              autofocus: true,
              onKeyEvent: (node, event) => KeyEventResult.ignored,
              child: child,
            ),
          ),
        ),
      ),
    ),
  );

  Widget seamControls() => PlayerControlsSeam(
    builder: (context) => PlexVideoControls(
      player: player,
      volumeController: volume,
      metadata: testMediaItem(id: 'real-keys'),
      toastController: toast,
      chromeController: chrome,
      hasFirstFrame: hasFirstFrame,
      canNavigateMediaItems: true,
      canControl: true,
      onPlayPauseRequested: (_) async {},
    ),
  );

  Future<void> press(WidgetTester tester, LogicalKeyboardKey key) async {
    await tester.sendKeyDownEvent(key);
    await tester.pump();
    await tester.sendKeyUpEvent(key);
    await tester.pump(const Duration(milliseconds: 100));
  }

  String? focusLabel() => FocusManager.instance.primaryFocus?.debugLabel;

  Future<void> mount(WidgetTester tester) async {
    await tester.pumpWidget(shell(const SizedBox.expand()));
    await tester.pump();
    await tester.pumpWidget(shell(seamControls()));
    await tester.pump(const Duration(milliseconds: 300));
  }

  /// Keith's screen takes the remote back to its own node after sheets close and while the player starts.
  Future<void> screenTakesFocus(WidgetTester tester) async {
    screenFocusNode.requestFocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 12));
  }

  testWidgets('arrows move focus along the row, Down stays, Up goes to the seek bar', (tester) async {
    await mount(tester);
    expect(focusLabel(), 'ng-player-osd');
    await press(tester, LogicalKeyboardKey.select);
    expect(focusLabel(), 'ng-player-play');
    await screenTakesFocus(tester);
    expect(focusLabel(), 'ng-player-play', reason: 'the overlay takes the remote back from the screen node');
    final start = player.state.position;
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusLabel(), 'ng-player-forward30');
    expect(player.state.position, start, reason: 'Right with the controls up moves focus, it does not seek');
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(focusLabel(), 'ng-player-play');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusLabel(), 'ng-player-play', reason: 'Down from the row does nothing');
    await press(tester, LogicalKeyboardKey.arrowUp);
    expect(focusLabel(), 'ng-player-timeline');
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusLabel(), 'ng-player-play');
    await unmount(tester);
  });

  testWidgets('with the controls hidden Left and Right seek, and the screen node cannot keep them', (tester) async {
    await mount(tester);
    await screenTakesFocus(tester);
    expect(focusLabel(), 'ng-player-osd');
    final start = player.state.position;
    await press(tester, LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(seconds: 1));
    expect(player.state.position, greaterThan(start));
    await unmount(tester);
  });

  testWidgets('the tracks panel takes focus although the screen node holds it; Back closes only the panel', (
    tester,
  ) async {
    await mount(tester);
    await press(tester, LogicalKeyboardKey.select);
    for (var i = 0; i < 6 && focusLabel() != 'ng-player-tracks'; i++) {
      await press(tester, LogicalKeyboardKey.arrowLeft);
    }
    await press(tester, LogicalKeyboardKey.select);
    // The device: his screen takes the remote back to its own node while the panel opens.
    await screenTakesFocus(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NgTracksSheet), findsOneWidget);
    expect(focusLabel(), startsWith('ng-tracks-audio'), reason: 'a row of the panel holds the remote');
    final first = focusLabel();
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusLabel(), startsWith('ng-tracks-audio'));
    expect(focusLabel(), isNot(first), reason: 'Down moves along the audio list');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusLabel(), startsWith('ng-tracks-sub'), reason: 'Right goes to the subtitles');
    await screenTakesFocus(tester);
    expect(focusLabel(), startsWith('ng-tracks-'), reason: 'the panel takes it back from the screen node');
    await press(tester, LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NgTracksSheet), findsNothing, reason: 'Back closes the panel, not the player');
    expect(focusLabel(), 'ng-player-tracks');
    await unmount(tester);
  });

  testWidgets('after picking a subtitle row Back closes only the panel; Right and Left land beside the row', (
    tester,
  ) async {
    await mount(tester);
    await press(tester, LogicalKeyboardKey.select);
    for (var i = 0; i < 6 && focusLabel() != 'ng-player-tracks'; i++) {
      await press(tester, LogicalKeyboardKey.arrowLeft);
    }
    await press(tester, LogicalKeyboardKey.select);
    await screenTakesFocus(tester);
    await tester.pump(const Duration(milliseconds: 400));
    final firstAudio = focusLabel();
    expect(firstAudio, startsWith('ng-tracks-audio'));
    // Right from the top audio row lands on the top subtitle row (Off), at the same height.
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusLabel(), 'ng-tracks-sub-off', reason: 'the row beside it, not the last one');
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(focusLabel(), firstAudio, reason: 'Left returns to the audio row it came from');
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowDown);
    expect(focusLabel(), startsWith('ng-tracks-sub-'));
    await press(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 200));
    expect(player.picked, isNotEmpty, reason: 'OK picked the subtitle');
    // The device: the pick leaves nothing focused for a moment, then his screen takes the remote; Back must still
    // close only the panel.
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(focusLabel(), startsWith('ng-tracks-'), reason: 'a pick that leaves no focus is repaired');
    await screenTakesFocus(tester);
    expect(focusLabel(), startsWith('ng-tracks-'), reason: 'the panel keeps the remote after a pick');
    await press(tester, LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NgTracksSheet), findsNothing);
    expect(find.byType(NgPlayerOsd), findsOneWidget, reason: 'the player stays');
    await unmount(tester);
  });

  testWidgets('each button opens its own sheet, by key and by tap', (tester) async {
    // Audio and subtitles: Up to the seek bar is not needed; it is the first control of the row.
    await mount(tester);
    await press(tester, LogicalKeyboardKey.select);
    for (var i = 0; i < 6 && focusLabel() != 'ng-player-tracks'; i++) {
      await press(tester, LogicalKeyboardKey.arrowLeft);
    }
    expect(focusLabel(), 'ng-player-tracks');
    await press(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NgTracksSheet), findsOneWidget);
    expect(find.byType(NgMoreSheet), findsNothing);
    await press(tester, LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NgTracksSheet), findsNothing);

    await screenTakesFocus(tester);
    for (var i = 0; i < 12 && focusLabel() != 'ng-player-more'; i++) {
      await press(tester, LogicalKeyboardKey.arrowRight);
    }
    expect(focusLabel(), 'ng-player-more');
    await press(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NgMoreSheet), findsOneWidget);
    expect(find.byType(NgTracksSheet), findsNothing);
    await press(tester, LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 400));

    await screenTakesFocus(tester);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(focusLabel(), 'ng-player-chapters');
    await press(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NgChapterStrip), findsOneWidget);
    expect(find.byType(NgMoreSheet), findsNothing);
    // The strip draws its own timeline and times: the controls' ones are gone, not drawn under them.
    expect(find.byKey(const ValueKey('timeline')), findsNothing);
    expect(find.byKey(const ValueKey('elapsed')), findsNothing);
    expect(find.byKey(const ValueKey('remaining')), findsNothing);
    await unmount(tester);

    // The same three by tap.
    await mount(tester);
    await press(tester, LogicalKeyboardKey.select);
    await tester.tap(find.text(NgPlayerStrings.more));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NgMoreSheet), findsOneWidget);
    expect(find.byType(NgTracksSheet), findsNothing);
    await press(tester, LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.tap(find.text(NgPlayerStrings.audioAndSubtitles));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NgTracksSheet), findsOneWidget);
    expect(find.byType(NgMoreSheet), findsNothing);
    await unmount(tester);
  });

  // The device: Android turns the remote's Back into a pop of the route (WidgetsBinding.handlePopRoute), not only a
  // key event. A panel must take it; the player route must stay.
  Future<NavigatorState> mountRouted(WidgetTester tester) async {
    await tester.pumpWidget(
      InputModeTracker(
        child: MultiProvider(
          providers: [
            Provider<AppDatabase>.value(value: database),
            ChangeNotifierProvider<PlaybackStateProvider>.value(value: playbackState),
            ChangeNotifierProvider<WatchTogetherProvider>.value(value: watchTogether),
          ],
          child: MaterialApp(
            theme: ThemeData(extensions: const [testMonoTokens]),
            home: const Scaffold(body: Text('base-page')),
          ),
        ),
      ),
    );
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (_) => Scaffold(
            body: SizedBox(
              width: 1280,
              height: 720,
              child: Focus(
                focusNode: screenFocusNode,
                autofocus: true,
                onKeyEvent: (node, event) => KeyEventResult.ignored,
                child: seamControls(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    return navigator;
  }

  Future<void> systemBack(WidgetTester tester) async {
    await tester.binding.handlePopRoute();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> focusButton(WidgetTester tester, String label, LogicalKeyboardKey toward) async {
    await press(tester, LogicalKeyboardKey.select);
    for (var i = 0; i < 12 && focusLabel() != label; i++) {
      await press(tester, toward);
    }
    expect(focusLabel(), label);
  }

  testWidgets('system Back closes the tracks panel only; the player route stays and focus returns to the button', (
    tester,
  ) async {
    final navigator = await mountRouted(tester);
    await focusButton(tester, 'ng-player-tracks', LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.select);
    await screenTakesFocus(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NgTracksSheet), findsOneWidget);
    await systemBack(tester);
    expect(find.byType(NgTracksSheet), findsNothing, reason: 'the panel closed');
    expect(find.byType(NgPlayerOsd), findsOneWidget, reason: 'the player stays');
    expect(navigator.canPop(), isTrue, reason: 'the player route was not popped');
    expect(focusLabel(), 'ng-player-tracks');

    // Open it again, pick a subtitle, system Back right after the pick.
    await press(tester, LogicalKeyboardKey.select);
    await screenTakesFocus(tester);
    await tester.pump(const Duration(milliseconds: 400));
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowDown);
    await press(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 200));
    FocusManager.instance.primaryFocus?.unfocus();
    await tester.pump(const Duration(milliseconds: 50));
    await systemBack(tester);
    expect(find.byType(NgTracksSheet), findsNothing);
    expect(navigator.canPop(), isTrue);
    await unmount(tester);
  });

  testWidgets('a Back key press closes the tracks panel on release, and the release never reaches the route', (
    tester,
  ) async {
    final navigator = await mountRouted(tester);
    await focusButton(tester, 'ng-player-tracks', LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.select);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(find.byType(NgTracksSheet), findsOneWidget, reason: 'the press is owned until its release');
    await tester.sendKeyUpEvent(LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NgTracksSheet), findsNothing);
    expect(navigator.canPop(), isTrue);
    await unmount(tester);
  });

  testWidgets('system Back closes the chapters strip and the More sheet (a page first), never the player', (
    tester,
  ) async {
    final navigator = await mountRouted(tester);
    await press(tester, LogicalKeyboardKey.select);
    await tester.tap(find.text(NgPlayerStrings.chapters));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NgChapterStrip), findsOneWidget);
    await systemBack(tester);
    expect(find.byType(NgChapterStrip), findsNothing, reason: 'the strip closed');
    expect(navigator.canPop(), isTrue, reason: 'the player route stays');

    await screenTakesFocus(tester);
    await press(tester, LogicalKeyboardKey.select);
    await tester.tap(find.text(NgPlayerStrings.more));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NgMoreSheet), findsOneWidget);
    await tester.tap(find.text(t.ng.s3c.player.more.speed));
    await tester.pump(const Duration(milliseconds: 400));
    await systemBack(tester);
    expect(find.byType(NgMoreSheet), findsOneWidget, reason: 'Back from the speed list returns to the menu');
    await systemBack(tester);
    expect(find.byType(NgMoreSheet), findsNothing, reason: 'Back from the menu closes the sheet');
    expect(find.byType(NgPlayerOsd), findsOneWidget);
    expect(navigator.canPop(), isTrue, reason: 'the player route stays');
    await unmount(tester);
  });

  testWidgets(
    'Back ladder: the Chapters strip closes first (Keith\'s screen node holding focus), then the OSD, then the player',
    (tester) async {
      final navigator = await mountRouted(tester);
      await focusButton(tester, 'ng-player-chapters', LogicalKeyboardKey.arrowRight);
      await press(tester, LogicalKeyboardKey.select);
      // The device: the screen node takes the remote back while the strip opens (an autofocus does not beat it).
      await screenTakesFocus(tester);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(NgChapterStrip), findsOneWidget);
      expect(focusLabel(), startsWith('ng-strip-'), reason: 'the strip holds focus itself, so Back is its own');

      await press(tester, LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byType(NgChapterStrip), findsNothing, reason: 'one Back closes the strip');
      expect(navigator.canPop(), isTrue, reason: 'and the player stays');
      expect(find.byKey(const ValueKey('timeline')), findsOneWidget, reason: 'back on the OSD controls');

      await press(tester, LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const ValueKey('timeline')), findsNothing, reason: 'a second Back hides the OSD');
      expect(navigator.canPop(), isTrue);

      await press(tester, LogicalKeyboardKey.escape);
      await tester.pump(const Duration(milliseconds: 400));
      expect(navigator.canPop(), isFalse, reason: 'only the third Back leaves the player');
      await unmount(tester);
    },
  );

  testWidgets('system Back from the Chapters strip opened by key closes only the strip', (tester) async {
    final navigator = await mountRouted(tester);
    await focusButton(tester, 'ng-player-chapters', LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.select);
    await screenTakesFocus(tester);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NgChapterStrip), findsOneWidget);
    await systemBack(tester);
    expect(find.byType(NgChapterStrip), findsNothing);
    expect(navigator.canPop(), isTrue, reason: 'the player route stays');
    await unmount(tester);
  });

  testWidgets('system Back closes any kit overlay over the player (timing card, version, subtitle sheets) only', (
    tester,
  ) async {
    final navigator = await mountRouted(tester);
    await press(tester, LogicalKeyboardKey.select);
    final context = tester.element(find.byType(NgPlayerOsd));
    for (final name in ['ng-player-timing', 'ng-stream-picker', 'ng-subtitle-search']) {
      unawaited(
        showNgOverlay<void>(
          context,
          name: name,
          motion: NgOverlayMotion.fromRight,
          builder: (_) => NgSheetFrame(
            title: name,
            child: NgSheetList(
              children: [NgRow(label: 'row $name', small: true, onPressed: () {})],
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('row $name'), findsOneWidget);
      await systemBack(tester);
      expect(find.text('row $name'), findsNothing, reason: '$name closed');
      expect(find.byType(NgPlayerOsd), findsOneWidget, reason: 'the player stays');
      expect(navigator.canPop(), isTrue);
    }
    await unmount(tester);
  });

  testWidgets('system Back dismisses the up-next card and never leaves the player', (tester) async {
    final navigator = await mountRouted(tester);
    var dismissed = 0;
    final playNode = FocusNode(debugLabel: 'upnext-play');
    addTearDown(playNode.dispose);
    // The card as the adapter stacks it over the player, here over a second route so the stack is observable.
    unawaited(
      navigator.push(
        MaterialPageRoute<void>(
          builder: (context) => Scaffold(
            body: Stack(
              children: [
                NgUpNextCard.positioned(
                  context,
                  const Size(1280, 720),
                  NgUpNextCard(
                    upNext: const NgUpNext(heading: 'Up next', title: 'Episode 2', secondsLeft: 8, totalSeconds: 10),
                    onPlay: () {},
                    onDismiss: () => dismissed++,
                    playFocusNode: playNode,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    playNode.requestFocus();
    await tester.pump();
    expect(find.byType(NgUpNextCard), findsOneWidget);
    await systemBack(tester);
    expect(dismissed, 1, reason: 'the card took the system Back');
    expect(find.byType(NgUpNextCard), findsOneWidget, reason: 'the route under the card was not popped');
    await unmount(tester);
  });
}

class _TogglePlayer implements Player {
  Duration _position = const Duration(minutes: 5);
  final StreamController<Duration> _positionController = StreamController<Duration>.broadcast();
  var pauses = 0;

  /// Moves the playhead and announces it on the position stream, the way a
  /// real player drives marker detection.
  void emitPosition(Duration position) {
    _position = position;
    _positionController.add(position);
  }

  Future<void> close() => _positionController.close();

  @override
  String get playerType => 'mpv';

  @override
  PlayerState get state => PlayerState(
    playing: true,
    position: _position,
    duration: const Duration(minutes: 45),
    seekable: true,
    tracks: const Tracks(
      audio: [
        AudioTrack(id: '1', language: 'eng', codec: 'eac3', channels: 6),
        AudioTrack(id: '2', language: 'spa', codec: 'ac3', channels: 6),
      ],
      subtitle: [SubtitleTrack(id: '1', language: 'spa', codec: 'pgs')],
    ),
  );

  /// A real player announces the new playhead right after a seek; marker
  /// detection (and its focus handling) rides on that event.
  @override
  Future<void> seek(Duration position) async => emitPosition(position);

  @override
  Future<void> pause() async => pauses++;

  final List<String> picked = [];

  @override
  Future<void> setProperty(String name, String value) async {}

  @override
  Future<void> selectSubtitleTrack(SubtitleTrack track) async => picked.add('sub:${track.id}');

  @override
  Future<void> selectAudioTrack(AudioTrack track) async => picked.add('audio:${track.id}');

  @override
  PlayerStreams get streams => PlayerStreams(
    playing: const Stream<bool>.empty(),
    completed: const Stream<bool>.empty(),
    buffering: const Stream<bool>.empty(),
    position: _positionController.stream,
    duration: const Stream<Duration>.empty(),
    seekable: const Stream<bool>.empty(),
    buffer: const Stream<Duration>.empty(),
    volume: const Stream<double>.empty(),
    rate: const Stream<double>.empty(),
    tracks: const Stream<Tracks>.empty(),
    track: const Stream<TrackSelection>.empty(),
    log: const Stream<PlayerLog>.empty(),
    error: const Stream<PlayerError>.empty(),
    audioDevice: const Stream<AudioDevice>.empty(),
    audioDevices: const Stream<List<AudioDevice>>.empty(),
    bufferRanges: const Stream<List<BufferRange>>.empty(),
    playbackRestart: const Stream<void>.empty(),
    backendSwitched: const Stream<void>.empty(),
  );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
