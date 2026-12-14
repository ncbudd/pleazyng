import 'package:flutter/foundation.dart';

import '../../../media/library_query.dart';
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

/// Loads only the pages a viewer reaches in a long collection or playlist.
abstract interface class NgPagedListSource implements NgListSource {
  Future<LibraryPage<MediaItem>> page(NgListSubject subject, int offset);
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
  int _epoch = 0;
  int _total = 0;
  bool _estimated = false;
  bool _loadingMore = false;
  bool _moreFailed = false;
  int get count => _loading
      ? (subject.countHint ?? 0)
      : _estimated
      ? _items.length
      : _total;
  bool get hasMore => _items.length < _total;
  bool get moreFailed => _moreFailed;

  void _append(LibraryPage<MediaItem> page) {
    if (page.offset != _items.length) throw const FormatException('Unexpected list offset');
    if (page.items.isEmpty && !_estimated && page.totalCount > _items.length) {
      throw const FormatException('Incomplete list');
    }
    _items.addAll(page.items);
    _estimated = page.hasEstimatedTotal;
    _total = page.items.isEmpty || page.totalCount < _items.length ? _items.length : page.totalCount;
  }

  Future<void> load() async {
    final epoch = ++_epoch;
    _loading = true;
    _failed = false;
    _loadingMore = false;
    _moreFailed = false;
    _total = 0;
    _estimated = false;
    _items = [];
    _notify();
    try {
      final reader = source;
      if (reader is NgPagedListSource) {
        final page = await reader.page(subject, 0);
        if (_disposed || epoch != _epoch) return;
        _append(page);
      } else {
        final list = await reader.items(subject);
        if (_disposed || epoch != _epoch) return;
        _items = list;
        _total = list.length;
      }
    } catch (_) {
      if (_disposed || epoch != _epoch) return;
      _failed = true;
    }
    _loading = false;
    _notify();
  }

  Future<void> loadMore({bool retry = false}) async {
    final reader = source;
    if (_disposed || !hasMore || _loading || _loadingMore || (_moreFailed && !retry) || reader is! NgPagedListSource) {
      return;
    }
    _loadingMore = true;
    final epoch = _epoch;
    try {
      final page = await reader.page(subject, _items.length);
      if (_disposed || epoch != _epoch) return;
      _append(page);
      _moreFailed = false;
    } catch (_) {
      if (_disposed || epoch != _epoch) return;
      _moreFailed = true;
    }
    _loadingMore = false;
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
    if (hasMore) return null;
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
