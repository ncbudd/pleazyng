import 'package:flutter/foundation.dart';

import '../../../media/lyrics.dart';
import '../../../media/media_item.dart';

enum NgRepeat { off, all, one }

/// A track waiting in the queue: [index] is its place in the queue (for jumping to it).
@immutable
class NgQueueEntry {
  const NgQueueEntry({required this.track, required this.index});

  final MediaItem track;
  final int index;
}

/// What the Now playing page reads: Keith's music session as plain values. The app version wraps
/// `MusicPlaybackService`; tests use a fake.
abstract interface class NgPlayerSource implements Listenable {
  /// Null when nothing plays (the page then closes).
  MediaItem? get track;
  bool get playing;
  bool get shuffled;
  NgRepeat get repeat;
  Duration get position;

  /// Zero while unknown.
  Duration get duration;
  Stream<Duration> get positions;

  /// Where the queue came from ("Sunday morning"), or null.
  String? get fromTitle;

  /// The next tracks of the queue (the page shows five).
  List<NgQueueEntry> get upNext;

  /// "FLAC 1,411 kbps  ·  Living room", or null.
  String? get signalLine;

  /// Playback failures worth telling the person about (localized text).
  Stream<String> get errorMessages;

  Future<Lyrics?> lyricsFor(MediaItem track);
}
