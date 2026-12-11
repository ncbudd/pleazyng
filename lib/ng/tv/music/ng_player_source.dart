import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/lyrics.dart';
import '../../../media/media_item.dart';
import '../../../mpv/mpv.dart' show PlayerInitializationException;
import '../../../services/music/music_playback_output.dart';
import '../../../services/music/music_playback_service.dart';
import '../../../utils/error_message_utils.dart';
import '../../../utils/formatters.dart';
import '../../core/music/ng_player_model.dart';

/// The app's player data: Keith's `MusicPlaybackService` (queue, position, modes) as plain values.
class AppNgPlayerSource extends ChangeNotifier implements NgPlayerSource {
  AppNgPlayerSource(this._service) {
    _service.addListener(_tick);
  }

  factory AppNgPlayerSource.of(BuildContext context) => AppNgPlayerSource(context.read<MusicPlaybackService>());

  final MusicPlaybackService _service;
  final Map<String, Future<Lyrics?>> _lyrics = {};
  bool _disposed = false;

  void _tick() {
    if (!_disposed) notifyListeners();
  }

  @override
  MediaItem? get track => _service.currentTrack;
  @override
  bool get playing => _service.isPlaying;
  @override
  bool get shuffled => _service.shuffled;
  @override
  NgRepeat get repeat => switch (_service.repeatMode) {
    MusicRepeatMode.off => NgRepeat.off,
    MusicRepeatMode.all => NgRepeat.all,
    MusicRepeatMode.one => NgRepeat.one,
  };
  @override
  Duration get position => _service.position;
  @override
  Duration get duration => _service.duration ?? Duration.zero;
  @override
  Stream<Duration> get positions => _service.positionStream;

  @override
  String? get fromTitle {
    final track = this.track;
    final context = _service.playContext;
    if (track == null) return null;
    // Album and ad-hoc queues follow the album of the playing track, like Keith's screen.
    final follows =
        context == null || context.kind == MusicPlayContextKind.album || context.kind == MusicPlayContextKind.tracks;
    final title = (follows ? track.albumTitle : context.title)?.trim();
    return title == null || title.isEmpty ? null : title;
  }

  @override
  List<NgQueueEntry> get upNext {
    final queue = _service.queue;
    final start = _service.currentIndex + 1;
    if (start < 1 || start >= queue.length) return const [];
    return [for (var i = start; i < queue.length && i < start + 5; i++) NgQueueEntry(track: queue[i], index: i)];
  }

  @override
  String? get signalLine {
    final version = track?.mediaVersions?.firstOrNull;
    final output = _service is MusicOutputControls ? (_service as MusicOutputControls).remoteOutputName : null;
    final format = version == null
        ? null
        : [
            if ((version.container ?? '').isNotEmpty) version.container!.toUpperCase(),
            if ((version.bitrate ?? 0) > 0) '${version.bitrate} kbps',
          ].join(' ');
    final parts = [if ((format ?? '').isNotEmpty) format!, ?output];
    return parts.isEmpty ? null : parts.join('  ·  ');
  }

  @override
  Stream<String> get errorMessages => _service.errors.map(
    (error) => error is PlayerInitializationException
        ? t.messages.playbackFailed
        : t.messages.errorLoading(error: localizedErrorReason(error)),
  );

  @override
  Future<Lyrics?> lyricsFor(MediaItem track) => _lyrics.putIfAbsent(track.globalKey, () => _service.fetchLyrics(track));

  /// "1:14" style clock for the page.
  static String clock(Duration d) => formatDurationTimestamp(d);

  @override
  void dispose() {
    _disposed = true;
    _service.removeListener(_tick);
    super.dispose();
  }
}
