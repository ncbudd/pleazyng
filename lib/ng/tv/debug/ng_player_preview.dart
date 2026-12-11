import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/player/ng_player_model.dart';
import '../../../services/sleep_timer_service.dart';
import '../player/ng_player_more.dart';
import '../player/ng_player_osd.dart';
import '../player/ng_player_panels.dart';

/// Debug-only (`--dart-define=NG_PREVIEW=player`): the TV player controls over a dark frame with a made-up
/// episode, for emulator checks that must not press Play on a real library item. Nothing is played or sent:
/// position runs on a timer, and every command only shows what it would do in the notice at the top right.
class NgPlayerPreview extends StatefulWidget {
  const NgPlayerPreview({super.key});

  @override
  State<NgPlayerPreview> createState() => _NgPlayerPreviewState();
}

class _NgPlayerPreviewState extends State<NgPlayerPreview> implements NgPlayerCommands {
  late final ValueNotifier<NgPlayerState> _state = ValueNotifier(_make());
  Timer? _tick;
  String? _notice;
  Duration _position = const Duration(minutes: 12, seconds: 5);
  bool _playing = true;
  double _speed = 1.0;
  double _zoom = 1.0;
  final _autoPlayNext = ValueNotifier<bool>(true);

  static const _chapters = [
    NgPlayerChapter(start: Duration.zero, title: 'Cold open'),
    NgPlayerChapter(start: Duration(minutes: 6), title: 'Opening titles'),
    NgPlayerChapter(start: Duration(minutes: 13), title: 'The meeting'),
    NgPlayerChapter(start: Duration(minutes: 27), title: 'The long way home'),
    NgPlayerChapter(start: Duration(minutes: 41), title: 'Credits'),
  ];

  NgPlayerState _make() => NgPlayerState(
    title: 'Preview show',
    facts: 'S1 E4 · A made-up episode · 4K · English DD+ 5.1',
    position: _position,
    duration: const Duration(minutes: 47),
    playing: _playing,
    chapters: _chapters,
    versionLabel: '4K',
    isEpisode: true,
    canPrevious: true,
    canNext: true,
    canStop: true,
    notice: _notice,
    summary:
        'A made-up synopsis for the pause panel: two lines at most, so a long description is cut with an ellipsis '
        'and never pushes the controls around. Nothing here comes from a server.',
    skip: const NgSkipOffer(
      kind: NgSkipKind.intro,
      end: Duration(minutes: 13),
      shownFrom: Duration(minutes: 11, seconds: 50),
      shownUntil: Duration(minutes: 13),
    ),
    audio: const [
      NgPlayerTrack(id: 'a1', label: 'English', detail: 'DD+ 5.1', selected: true),
      NgPlayerTrack(id: 'a2', label: 'Español', detail: 'DD 5.1'),
    ],
    subtitles: const [
      NgPlayerTrack(id: 's1', label: 'English', selected: true),
      NgPlayerTrack(id: 's2', label: 'Español'),
    ],
    fineTune: const NgFineTune(subtitleTiming: '0.0 s', subtitleStyle: 'Medium', audioTiming: '0 ms'),
  );

  void _publish([String? notice]) {
    _notice = notice ?? _notice;
    _state.value = _make();
  }

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_playing) return;
      _position += const Duration(seconds: 1);
      _publish();
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _autoPlayNext.dispose();
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF14110F),
    body: NgPlayerOsd(
      state: _state,
      commands: this,
      onOpenTracks: () => unawaited(showNgTracksSheet(context, state: _state, commands: this)),
      onOpenChapters: () => _publish('Chapters (preview)'),
    ),
  );

  @override
  void playPause() {
    _playing = !_playing;
    _publish();
  }

  @override
  void seekTo(Duration position) {
    _position = position;
    _publish();
  }

  @override
  void skip() {
    _position = const Duration(minutes: 13);
    _publish('Skipped the intro');
  }

  @override
  void playNext() => _publish('Would play the next episode');

  @override
  void playPrevious() => _publish('Would play the previous episode');

  @override
  void stop() => _publish('Would stop and leave');

  @override
  void dismissUpNext() {}

  @override
  void playQueueEntry(String id) => _publish('Would play $id');

  @override
  void selectAudio(String id) => _publish('Would pick audio $id');

  @override
  void selectSubtitle(String? id) => _publish('Would pick subtitles $id');

  @override
  void openVersions(BuildContext context) => _publish('Versions (preview)');

  @override
  void openMore(BuildContext context) => unawaited(
    showNgMoreSheet(
      context,
      config: NgMoreConfig(
        title: 'Preview show',
        speed: _speed,
        onSpeed: (rate) async {
          _speed = rate;
          _publish('Would set speed $rate');
        },
        zoom: _zoom,
        onZoom: (zoom) {
          _zoom = zoom;
          _publish('Would set zoom $zoom');
        },
        autoPlayNext: _autoPlayNext,
        onAutoPlayNext: (on) {
          _autoPlayNext.value = on;
          _publish('Would set auto-play next $on');
        },
        sleepTimer: SleepTimerService(),
        subtitleTiming: '0.0 s',
        openSubtitleTiming: (_) => _publish('Subtitle timing (preview)'),
        audioTiming: '0 ms',
        openAudioTiming: (_) => _publish('Audio timing (preview)'),
        openAdvanced: (_) => _publish('All player options (preview)'),
      ),
    ),
  );

  @override
  void openSubtitleTiming(BuildContext context) => _publish('Subtitle timing (preview)');

  @override
  void openSubtitleStyle(BuildContext context) => _publish('Subtitle style (preview)');

  @override
  void openAudioTiming(BuildContext context) => _publish('Audio timing (preview)');

  @override
  void findSubtitles(BuildContext context) => _publish('Find subtitles (preview)');

  @override
  void openSubtitleOptions(BuildContext context) => _publish('More subtitle options (preview)');

  @override
  void openSecondSubtitle(BuildContext context) => _publish('Second subtitle (preview)');

  @override
  ImageProvider? thumbnailAt(Duration at) => null;

  @override
  void exit() => Navigator.of(context).pop();
}
