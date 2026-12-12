import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_source_info.dart';
import 'package:plezy/mpv/mpv.dart' show AudioTrack, SubtitleTrack;
import 'package:plezy/navigation/ui_hooks.dart';
import 'package:plezy/ng/tv/detail/ng_detail_actions.dart';
import 'package:plezy/ng/tv/player/ng_player_dialogs.dart';
import 'package:plezy/screens/media_detail/pre_play_tracks.dart';
import 'package:plezy/services/settings_service.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';

/// The detail pages' "Audio & subtitles" pill opens the real NG pre-play chooser in choose-only mode: the confirm
/// reads Done and only saves the pick; Play, Resume and Start over then use it; Back keeps the old pick.
void main() {
  final item = testMediaItem(id: 'e1', backend: MediaBackend.plex, kind: MediaKind.episode, title: 'Rainbow');
  final source = MediaSourceInfo(
    videoUrl: '',
    audioTracks: [
      MediaAudioTrack(id: 101, index: 1, codec: 'truehd', languageCode: 'eng', channels: 8, selected: true),
      MediaAudioTrack(id: 102, index: 2, codec: 'aac', languageCode: 'fra', channels: 2, selected: false),
    ],
    subtitleTracks: [
      MediaSubtitleTrack(id: 201, index: 3, codec: 'srt', languageCode: 'eng', selected: false, forced: false),
    ],
    chapters: const [],
  );

  final launched = <(AudioTrack?, SubtitleTrack?)>[];
  late AppDetailActions actions;
  late BuildContext context;

  setUp(() async {
    launched.clear();
    AppDetailActions.forgetPickedTracks();
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
    UiHooks.prePlayTracks = ngPrePlayTracksBuilder;
    actions = AppDetailActions(
      // "Choose tracks before playback" is off: Play asks nothing and uses the pick.
      chooseTracks: (context, item, {mediaIndex}) async => noPrePlaybackTrackChoice,
      chooseNow: (context, item, {mediaIndex}) =>
          showPrePlaybackTrackDialog(context, item: item, source: source, chooseOnly: true),
      launch:
          (
            context, {
            required metadata,
            preferredAudioTrack,
            preferredSubtitleTrack,
            selectedMediaIndex,
            resolveWatchState = true,
          }) async {
            launched.add((preferredAudioTrack, preferredSubtitleTrack));
            return true;
          },
    );
  });
  tearDown(() {
    UiHooks.reset();
    SettingsService.resetForTesting();
  });

  Future<void> pumpHost(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1920, 1080);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const Scaffold();
          },
        ),
      ),
    );
  }

  Future<void> key(WidgetTester tester, LogicalKeyboardKey k) async {
    await tester.sendKeyEvent(k);
    await tester.pump(const Duration(milliseconds: 50));
  }

  bool onKey(String value) {
    var found = false;
    FocusManager.instance.primaryFocus?.context?.visitAncestorElements((e) {
      if (e.widget.key == ValueKey(value)) found = true;
      return !found;
    });
    return found;
  }

  /// Presses Up/Down until the focus sits in the widget with [value] as key.
  Future<void> moveTo(WidgetTester tester, String value) async {
    for (var i = 0; i < 24 && !onKey(value); i++) {
      await key(tester, i < 12 ? LogicalKeyboardKey.arrowUp : LogicalKeyboardKey.arrowDown);
    }
    expect(onKey(value), isTrue, reason: 'focus reached $value');
  }

  /// Opens the chooser, picks the French audio and presses Done.
  Future<Future<bool>> openAndPickFrench(WidgetTester tester) async {
    final result = actions.chooseAudioAndSubtitles(context, item);
    await tester.pumpAndSettle();
    expect(find.text(t.ng.done), findsOneWidget);
    expect(find.text(t.common.play), findsNothing, reason: 'choose-only mode has no Play');
    await moveTo(tester, 'ng-pretracks-audio-2');
    await key(tester, LogicalKeyboardKey.select);
    return result;
  }

  testWidgets('Done saves the pick without starting playback; the next Play uses it', (tester) async {
    await pumpHost(tester);
    final result = await openAndPickFrench(tester);
    await moveTo(tester, 'ng-pretracks-confirm');
    await key(tester, LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(await result, isTrue);
    expect(find.text(t.ng.done), findsNothing, reason: 'the chooser closed');
    expect(launched, isEmpty, reason: 'Done does not play');

    actions.playEpisode(context, item);
    await tester.pump();
    expect(launched, hasLength(1));
    expect(launched.single.$1?.id, 'source:102');
    actions.playFromStart(context, item);
    await tester.pump();
    expect(launched.last.$1?.id, 'source:102', reason: 'Start over uses the pick too');
  });

  testWidgets('system Back keeps the old pick and starts nothing', (tester) async {
    await pumpHost(tester);
    // A first pick of French, confirmed.
    var result = await openAndPickFrench(tester);
    await moveTo(tester, 'ng-pretracks-confirm');
    await key(tester, LogicalKeyboardKey.select);
    await tester.pumpAndSettle();
    expect(await result, isTrue);

    // A second chooser, English picked again, then Back instead of Done.
    result = actions.chooseAudioAndSubtitles(context, item);
    await tester.pumpAndSettle();
    await moveTo(tester, 'ng-pretracks-audio-1');
    await key(tester, LogicalKeyboardKey.select);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(await result, isFalse);
    expect(find.text(t.ng.done), findsNothing);
    expect(launched, isEmpty);

    actions.playEpisode(context, item);
    await tester.pump();
    expect(launched.single.$1?.id, 'source:102', reason: 'the old pick stays');
  });

  testWidgets('Play\'s own pre-play dialog keeps the Play button', (tester) async {
    await pumpHost(tester);
    unawaited(showPrePlaybackTrackDialog(context, item: item, source: source));
    await tester.pumpAndSettle();
    expect(find.text(t.common.play), findsOneWidget);
    expect(find.text(t.ng.done), findsNothing);
  });
}
