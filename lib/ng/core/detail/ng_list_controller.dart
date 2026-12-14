import 'package:flutter/foundation.dart';

import '../../../media/media_item.dart';
import '../../../media/media_playlist.dart';

/// What a collection or a playlist page is about: the record the app opened, reduced to what the pages draw.
@immutable
class NgListSubject {
  const NgListSubject({
    required this.id,
    required this.isPlaylist,
    required this.title,
    this.summary,
    this.serverId,
    this.serverName,
    this.posterPath,
    this.artPath,
    this.countHint,
    this.durationMs,
    this.collection,
    this.playlist,
  });

  /// A server collection (a [MediaItem] of kind collection).
  factory NgListSubject.collection(MediaItem item) => NgListSubject(
    id: item.id,
    isPlaylist: false,
    title: item.displayTitle,
    summary: item.summary,
    serverId: item.serverId,
    serverName: item.serverName,
    posterPath: item.thumbPath,
    artPath: item.artPath ?? item.thumbPath,
    collection: item,
  );

  /// A playlist record.
  factory NgListSubject.playlist(MediaPlaylist playlist) => NgListSubject(
    id: playlist.id,
    isPlaylist: true,
    title: playlist.displayTitle,
    summary: playlist.summary,
    serverId: playlist.serverId,
    serverName: playlist.serverName,
    posterPath: playlist.displayImagePath,
    artPath: playlist.displayImagePath,
    countHint: playlist.leafCount,
    durationMs: playlist.durationMs,
    playlist: playlist,
  );

  final String id;
  final bool isPlaylist;
  final String title;
  final String? summary;
  final String? serverId;
  final String? serverName;
  final String? posterPath;
  final String? artPath;
  final int? countHint;
  final int? durationMs;
  final MediaItem? collection;
  final MediaPlaylist? playlist;

  /// The object the app's own playback and navigation helpers take.
  Object get record => isPlaylist ? playlist! : collection!;
}

/// The page's calls into the app: its items, and playing them.
abstract interface class NgListSource {
  /// Every item of [subject], in the server's order.
  Future<List<MediaItem>> items(NgListSubject subject);

  /// Plays the list in order, or shuffled; [start] begins at that item (ignored when shuffling).
  Future<void> play(NgListSubject subject, {required bool shuffle, MediaItem? start});
}

/// Loads a collection's or playlist's items and answers the facts the two pages show.
class NgListController extends ChangeNotifier {
  NgListController({required this.subject, required this.source});

  final NgListSubject subject;
  final NgListSource source;

  List<MediaItem> _items = const [];
  bool _loading = true;
  bool _failed = false;
  bool _disposed = false;

  List<MediaItem> get items => _items;
  bool get isLoading => _loading;
  bool get failed => _failed;
  int get count => _loading ? (subject.countHint ?? 0) : _items.length;

  Future<void> load() async {
    _loading = true;
    _failed = false;
    _notify();
    try {
      final list = await source.items(subject);
      if (_disposed) return;
      _items = list;
    } catch (_) {
      if (_disposed) return;
      _items = const [];
      _failed = true;
    }
    _loading = false;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Titles not watched yet (items without a watched state count as unwatched).
  int get unwatched => _items.where((i) => !i.isWatched).length;

  /// The first item not watched: where "Play in order" will start from the viewer's point of view (the app's
  /// launcher still builds the queue from the head). Null when everything is watched or the list is empty.
  int? get firstUnwatchedIndex {
    final i = _items.indexWhere((e) => !e.isWatched);
    return i < 0 ? null : i;
  }

  ({int from, int to})? get years {
    final ys = [
      for (final i in _items)
        if (i.year != null && i.year! > 0) i.year!,
    ];
    if (ys.isEmpty) return null;
    ys.sort();
    return (from: ys.first, to: ys.last);
  }

  /// The total running time, from the playlist record or the items.
  int? get totalDurationMs {
    if (subject.durationMs != null && subject.durationMs! > 0) return subject.durationMs;
    var sum = 0;
    for (final i in _items) {
      sum += i.durationMs ?? 0;
    }
    return sum > 0 ? sum : null;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
