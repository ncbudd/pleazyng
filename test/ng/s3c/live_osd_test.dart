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
import 'package:plezy/models/livetv_program.dart';
import 'package:plezy/mpv/mpv.dart';
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/player/ng_live_osd.dart';
import 'package:plezy/ng/tv/player/ng_player_more.dart';
import 'package:plezy/ng/tv/player/ng_player_adapter.dart';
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

  late _LivePlayer player;
  late PlayerChromeController chrome;
  late PlayerToastController toast;
  late VideoVolumeController volume;
  late PlaybackStateProvider playbackState;
  late WatchTogetherProvider watchTogether;
  late AppDatabase database;
  late ValueNotifier<bool> hasFirstFrame;
  late SettingsService settings;
  late FocusNode screenFocusNode;
  final steps = <int>[];
  final seeks = <int>[];
  var picked = 0;
  var jumped = 0;
  var recorded = 0;
  var extended = 0;
  var scheduled = false;
  var withGuide = true;
  var timeshift = true;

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
    player = _LivePlayer();
    chrome = PlayerChromeController(initiallyVisible: false);
    toast = PlayerToastController();
    volume = VideoVolumeController(player: player, settings: settings, initialVolume: 100);
    playbackState = PlaybackStateProvider();
    watchTogether = WatchTogetherProvider();
    hasFirstFrame = ValueNotifier<bool>(true);
    screenFocusNode = FocusNode(debugLabel: 'VideoPlayerScreen');
    UiHooks.playerControls = ngPlayerControlsBuilder;
    steps.clear();
    seeks.clear();
    picked = jumped = recorded = extended = 0;
    scheduled = false;
    withGuide = true;
    timeshift = true;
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

  LiveTvProgram program() {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    return LiveTvProgram(title: 'The Late Show', beginsAt: now - 1800, endsAt: now + 1800);
  }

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

  Widget liveControls() => PlayerControlsSeam(
    builder: (context) => PlexVideoControls(
      player: player,
      volumeController: volume,
      metadata: testMediaItem(id: 'live-1'),
      toastController: toast,
      chromeController: chrome,
      hasFirstFrame: hasFirstFrame,
      canNavigateMediaItems: true,
      canControl: true,
      isLive: true,
      liveChannelName: 'BBC One',
      liveChannelNumber: '101',
      liveProgram: withGuide ? program : null,
      onLiveChannelStep: steps.add,
      onOpenLiveChannelPicker: () => picked++,
      onLiveSeekBy: timeshift
          ? (s) {
              seeks.add(s);
              return s;
            }
          : null,
      onJumpToLive: timeshift ? () => jumped++ : null,
      scheduledRecordingControl: scheduled
          ? (fallback, {focusNode}) => IconButton(
              focusNode: focusNode,
              tooltip: t.viewing.extendRecording,
              icon: const Icon(Icons.more_time),
              onPressed: () => extended++,
            )
          : null,
      onToggleLiveRecording: () => recorded++,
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
    await tester.pumpWidget(shell(liveControls()));
    await tester.pump(const Duration(milliseconds: 300));
  }

  Future<void> screenTakesFocus(WidgetTester tester) async {
    screenFocusNode.requestFocus();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Future<void> unmount(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 12));
  }

  testWidgets('Live TV gets the NG overlay, not his controls; OK shows the channel and programme', (tester) async {
    await mount(tester);
    expect(find.byType(NgLiveOsd), findsOneWidget);
    expect(find.text('The Late Show'), findsNothing, reason: 'hidden until a key');
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('The Late Show'), findsOneWidget);
    expect(find.textContaining('101 · BBC One'), findsOneWidget);
    expect(focusLabel(), 'ng-live-play');
    await unmount(tester);
  });

  testWidgets('without guide data the channel name is the title', (tester) async {
    withGuide = false;
    await mount(tester);
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('BBC One'), findsOneWidget);
    expect(find.textContaining(t.ng.s3c.player.live.noGuide), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('arrows walk the row; the channel buttons zap; Channels and Go to live reach his handlers', (
    tester,
  ) async {
    await mount(tester);
    await screenTakesFocus(tester);
    await press(tester, LogicalKeyboardKey.select);
    expect(focusLabel(), 'ng-live-play');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusLabel(), 'ng-live-forward10');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusLabel(), 'ng-live-next-channel');
    await press(tester, LogicalKeyboardKey.select);
    expect(steps, [1]);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(focusLabel(), 'ng-live-prev-channel');
    await press(tester, LogicalKeyboardKey.select);
    expect(steps, [1, -1]);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(focusLabel(), 'ng-live-channels');
    await press(tester, LogicalKeyboardKey.select);
    expect(picked, 1);
    expect(find.text(t.ng.s3c.player.live.goLive).hitTestable(), findsOneWidget);
    expect(find.byKey(const ValueKey('live-next-channel')).hitTestable(), findsOneWidget);
    await tester.tap(find.text(t.ng.s3c.player.live.goLive));
    await tester.pump();
    expect(jumped, 1);
    await tester.tap(find.text(t.ng.s3c.player.live.record));
    await tester.pump();
    expect(recorded, 1);
    await unmount(tester);
  });

  testWidgets('the live remote reaches Extend after Record without toggling the manual recording', (tester) async {
    scheduled = true;
    await mount(tester);
    await screenTakesFocus(tester);
    await press(tester, LogicalKeyboardKey.select);
    for (var i = 0; i < 4; i++) {
      await press(tester, LogicalKeyboardKey.arrowRight);
    }
    expect(focusLabel(), 'ng-live-record');
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusLabel(), 'ng-live-extend');
    await press(tester, LogicalKeyboardKey.select);
    expect(extended, 1);
    expect(recorded, 0);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(focusLabel(), 'ng-live-more');
    await unmount(tester);
  });

  testWidgets('Left and Right with the controls hidden step the held stream; without it they do nothing', (
    tester,
  ) async {
    await mount(tester);
    await screenTakesFocus(tester);
    expect(focusLabel(), 'ng-live-osd');
    await press(tester, LogicalKeyboardKey.arrowRight);
    await press(tester, LogicalKeyboardKey.arrowLeft);
    expect(seeks, [10, -10]);
    await unmount(tester);

    timeshift = false;
    await mount(tester);
    await press(tester, LogicalKeyboardKey.arrowRight);
    expect(seeks, [10, -10], reason: 'no timeshift: nothing to step');
    await press(tester, LogicalKeyboardKey.select);
    expect(find.byKey(const ValueKey('live-forward10')), findsNothing);
    expect(find.byKey(const ValueKey('live-back10')), findsNothing);
    expect(find.byKey(const ValueKey('live-next-channel')), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('channel and digit keys are left to the screen', (tester) async {
    final keys = <LogicalKeyboardKey>[];
    await tester.pumpWidget(
      shell(
        Focus(
          onKeyEvent: (node, event) {
            if (event is KeyDownEvent) keys.add(event.logicalKey);
            return KeyEventResult.ignored;
          },
          child: liveControls(),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    await press(tester, LogicalKeyboardKey.channelUp);
    await press(tester, LogicalKeyboardKey.digit5);
    expect(keys, containsAll([LogicalKeyboardKey.channelUp, LogicalKeyboardKey.digit5]));
    await unmount(tester);
  });

  testWidgets('Back hides the controls first, then leaves; the controls hide on their own', (tester) async {
    await mount(tester);
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('The Late Show'), findsOneWidget);
    await press(tester, LogicalKeyboardKey.escape);
    expect(find.text('The Late Show'), findsNothing);
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('The Late Show'), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
    expect(find.text('The Late Show'), findsNothing);
    await unmount(tester);
  });

  testWidgets('system Back with the controls up leaves through his route; the tracks pill opens the panel', (
    tester,
  ) async {
    await mount(tester);
    await press(tester, LogicalKeyboardKey.select);
    await tester.tap(find.text(t.ng.s3c.player.osd.audioAndSubtitles));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NgTracksSheet), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(NgTracksSheet), findsNothing, reason: 'Back closes only the panel');
    expect(find.byType(NgLiveOsd), findsOneWidget);
    await unmount(tester);
  });

  testWidgets('an open sheet keeps the controls up: no hide timer, no focus pulled out of it', (tester) async {
    await mount(tester);
    await press(tester, LogicalKeyboardKey.select);
    await tester.tap(find.text(t.ng.s3c.player.osd.more));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NgMoreSheet), findsOneWidget);
    final inSheet = FocusManager.instance.primaryFocus;
    await tester.pump(const Duration(seconds: 9));
    expect(find.byType(NgMoreSheet), findsOneWidget, reason: 'the sheet is still open');
    expect(find.text('The Late Show'), findsOneWidget, reason: 'the controls under it stayed');
    expect(FocusManager.instance.primaryFocus, inSheet, reason: 'focus stays in the sheet');
    await press(tester, LogicalKeyboardKey.escape);
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NgMoreSheet), findsNothing);
    expect(find.text('The Late Show'), findsOneWidget);
    await tester.pump(const Duration(seconds: 7));
    expect(find.text('The Late Show'), findsNothing, reason: 'the timer runs again once it closed');
    await unmount(tester);
  });

  testWidgets('system Back with the controls up hides them first, then leaves the player', (tester) async {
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
                child: liveControls(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await press(tester, LogicalKeyboardKey.select);
    expect(find.text('The Late Show'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('The Late Show'), findsNothing, reason: 'Back hid the controls');
    expect(find.byType(NgLiveOsd), findsOneWidget, reason: 'the player stays');
    expect(navigator.canPop(), isTrue);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(NgLiveOsd, skipOffstage: false), findsNothing, reason: 'the second Back leaves');
    expect(find.text('base-page'), findsOneWidget);
    await tester.pump(const Duration(seconds: 12));
  });

  testWidgets('system Back with More open closes only the sheet; the controls and the player stay', (tester) async {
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
                child: liveControls(),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await press(tester, LogicalKeyboardKey.select);
    final osdState = tester.state(find.byType(NgLiveOsd));
    await tester.tap(find.text(t.ng.s3c.player.osd.more));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NgMoreSheet), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(NgMoreSheet), findsNothing, reason: 'Back closed the sheet');
    expect(identical(tester.state(find.byType(NgLiveOsd)), osdState), isTrue, reason: 'the OSD keeps its State');
    expect(find.text('The Late Show'), findsOneWidget, reason: 'the controls stayed');
    expect(find.byType(NgLiveOsd), findsOneWidget, reason: 'the player stayed');
    expect(navigator.canPop(), isTrue);
    await tester.pump(const Duration(seconds: 12));
  });
}

class _LivePlayer implements Player {
  final StreamController<Duration> _positionController = StreamController<Duration>.broadcast();

  Future<void> close() => _positionController.close();

  @override
  String get playerType => 'mpv';

  @override
  PlayerState get state => PlayerState(
    playing: true,
    position: const Duration(minutes: 5),
    duration: Duration.zero,
    seekable: false,
    tracks: const Tracks(
      audio: [AudioTrack(id: '1', language: 'eng', codec: 'eac3', channels: 6)],
      subtitle: [SubtitleTrack(id: '1', language: 'spa', codec: 'pgs')],
    ),
  );

  @override
  Future<void> setProperty(String name, String value) async {}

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
