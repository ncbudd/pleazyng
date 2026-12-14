import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/mpv/mpv.dart' show AudioTrack, SubtitleTrack;
import 'package:plezy/ng/core/detail/ng_versions.dart';
import 'package:plezy/ng/core/media/ng_format.dart';
import 'package:plezy/ng/tv/detail/ng_detail_actions.dart';
import 'package:plezy/screens/media_detail/pre_play_tracks.dart';
import 'package:plezy/services/settings_service.dart';

import '../../test_helpers/media_items.dart';
import '../../test_helpers/prefs.dart';
import 'detail_fixtures.dart';

/// "Choose tracks before playback" on the NG detail pages: every Play path asks first through
/// [choosePlaybackTracksFor] (Keith's probe and dialog), Cancel starts nothing, and what was chosen reaches the
/// player's preferred tracks.
class _Run {
  final asked = <String>[];
  final launched = <({String id, AudioTrack? audio, SubtitleTrack? subtitle, int? index, bool resolve})>[];
  PrePlaybackTrackChoice answer = noPrePlaybackTrackChoice;
  PrePlaybackTrackChoice nowAnswer = noPrePlaybackTrackChoice;

  late final actions = AppDetailActions(
    chooseTracks: (context, item, {mediaIndex}) async {
      asked.add('${item.id}@${mediaIndex ?? '-'}');
      return answer;
    },
    chooseNow: (context, item, {mediaIndex}) async => nowAnswer,
    launch:
        (
          context, {
          required metadata,
          preferredAudioTrack,
          preferredSubtitleTrack,
          selectedMediaIndex,
          resolveWatchState = true,
        }) async {
          launched.add((
            id: metadata.id,
            audio: preferredAudioTrack,
            subtitle: preferredSubtitleTrack,
            index: selectedMediaIndex,
            resolve: resolveWatchState,
          ));
          return true;
        },
  );
}

const _french = AudioTrack(id: 'source:2', title: 'French');
const _subs = SubtitleTrack(id: 'source:5', title: 'English');

void main() {
  late BuildContext context;
  final episode = testMediaItem(id: 'e1', backend: MediaBackend.plex, kind: MediaKind.episode, title: 'Rainbow');

  Future<void> pumpContext(WidgetTester tester) async {
    await tester.pumpWidget(
      Builder(
        builder: (c) {
          context = c;
          return const SizedBox();
        },
      ),
    );
  }

  setUp(() async {
    AppDetailActions.forgetPickedTracks();
    resetSharedPreferencesForTest();
    SettingsService.resetForTesting();
    await SettingsService.getInstance();
  });
  tearDown(SettingsService.resetForTesting);

  NgVersionOption option(int index) {
    final version = boardVersion(id: 'v$index', height: 2160, videoCodec: 'hevc', audioCodec: 'eac3', channels: 6);
    final item = boardMovie(id: 'm1', title: 'Avatar', year: 2009, library: 'Movies', version: version);
    return NgVersionOption(
      copy: item,
      mediaIndex: index,
      version: version,
      format: NgCopyFormat.of(version, libraryTitle: 'Movies'),
      stereo3d: false,
    );
  }

  testWidgets('a manual audio choice never leaks into another version', (tester) async {
    await pumpContext(tester);
    final a = _Run()..nowAnswer = (cancelled: false, audio: _french, subtitle: _subs);
    final b = _Run();
    await a.actions.chooseAudioAndSubtitles(context, option(0).copy, mediaIndex: 0);
    b.actions.play(context, option(1));
    await tester.pumpAndSettle();
    expect(b.launched.single.audio, isNull);
    expect(b.launched.single.subtitle, isNull);
  });
  testWidgets('a chosen audio and subtitle track reach the player on Play, Play episode and Start over', (
    tester,
  ) async {
    await pumpContext(tester);
    final run = _Run()..answer = (cancelled: false, audio: _french, subtitle: _subs);
    run.actions.play(context, option(1));
    run.actions.playEpisode(context, episode);
    run.actions.playFromStart(context, episode, mediaIndex: 2);
    await tester.pump();
    expect(run.asked, ['m1@1', 'e1@-', 'e1@2']);
    expect(run.launched.map((l) => (l.id, l.audio, l.subtitle, l.index, l.resolve)), [
      ('m1', _french, _subs, 1, true),
      ('e1', _french, _subs, null, true),
      ('e1', _french, _subs, 2, false),
    ]);
  });

  testWidgets('tracks picked in the Audio & subtitles chooser apply when Play starts next', (tester) async {
    await pumpContext(tester);
    final run = _Run()..nowAnswer = (cancelled: false, audio: _french, subtitle: _subs);
    expect(await run.actions.chooseAudioAndSubtitles(context, episode), isTrue);
    run.actions.playEpisode(context, episode);
    await tester.pump();
    expect(run.launched.single.audio, _french);
    expect(run.launched.single.subtitle, _subs);
  });

  testWidgets('Cancel in the Audio & subtitles chooser keeps nothing; no track rows choose nothing', (tester) async {
    await pumpContext(tester);
    final run = _Run()..nowAnswer = (cancelled: true, audio: null, subtitle: null);
    expect(await run.actions.chooseAudioAndSubtitles(context, episode), isFalse);
    run.nowAnswer = noPrePlaybackTrackChoice;
    expect(await run.actions.chooseAudioAndSubtitles(context, episode), isFalse);
    run.actions.playEpisode(context, episode);
    await tester.pump();
    expect(run.launched.single.audio, isNull);
  });

  testWidgets('Cancel starts nothing on any Play path', (tester) async {
    await pumpContext(tester);
    final run = _Run()..answer = (cancelled: true, audio: null, subtitle: null);
    run.actions.play(context, option(0));
    run.actions.playEpisode(context, episode);
    run.actions.playFromStart(context, episode);
    await tester.pump();
    expect(run.asked.length, 3);
    expect(run.launched, isEmpty);
  });

  testWidgets('no choice (setting off, nothing to choose): plays straight away with no preferred tracks', (
    tester,
  ) async {
    await pumpContext(tester);
    final run = _Run();
    run.actions.playEpisode(context, episode);
    await tester.pump();
    expect(run.launched.single.audio, isNull);
    expect(run.launched.single.subtitle, isNull);
  });

  testWidgets('the shared chooser with the setting off asks nothing and lets playback go ahead', (tester) async {
    await pumpContext(tester);
    final choice = await choosePlaybackTracksFor(context, episode);
    expect(choice, noPrePlaybackTrackChoice);
  });

  testWidgets('the shared chooser with the setting on but no server connection also goes ahead', (tester) async {
    await pumpContext(tester);
    final settings = await SettingsService.getInstance();
    await settings.write(SettingsService.chooseTracksBeforePlayback, true);
    final choice = await choosePlaybackTracksFor(context, episode);
    expect(choice.cancelled, isFalse);
  });
}
