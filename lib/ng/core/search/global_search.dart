import '../../../iptv/iptv_models.dart';
import '../../../sources/source_models.dart';
import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../media/media_person.dart';
import '../../../utils/app_logger.dart';
import '../titles/title_group.dart';
import '../titles/title_grouper.dart';

/// Where the global search gets its titles (every server of the profile in the app; a fake in tests).
abstract interface class NgSearchSource {
  Future<List<MediaItem>> search(String query);
}

/// What a source can add to the titles of its servers: the people of the servers (Keith's people search) and the
/// titles a connected Seerr knows that no server holds. Both are best effort: a failure is "none", never an error.
abstract interface class NgSearchExtras {
  Future<List<MediaPerson>> people(String query);

  /// Titles that can be requested; null when no request service is connected.
  Future<List<MediaItem>?> requestable(String query);
}

/// Independent legs of a profile search. A snapshot replaces the previous
/// one as results arrive, including any subsequent cross-source de-duplication.
class NgSearchBatch {
  const NgSearchBatch({
    this.items = const [],
    this.people = const [],
    this.requestable = const [],
    this.catalogs = const [],
    this.files = const [],
    this.vod = const [],
    this.finishedFiles = const {},
    this.finishedVod = const {},
    this.vodProfile,
    this.partial = false,
  });
  final List<MediaItem> items, requestable, catalogs;
  final List<MediaPerson> people;
  final List<SourceEntry> files;
  final List<IptvVodItem> vod;
  final Set<String> finishedFiles;
  final Set<IptvVodItem> finishedVod;
  final String? vodProfile;
  final bool partial;
}

abstract interface class NgProfileSearchSource implements NgSearchSource {
  Future<void> run(String query, ValueChanged<NgSearchBatch> publish);
  void cancel({bool resetSources = false});
}

enum NgSearchKind {
  movies(MediaKind.movie),
  shows(MediaKind.show),
  collections(MediaKind.collection),
  people(null),
  requestable(null),
  seasons(MediaKind.season),
  episodes(MediaKind.episode),
  artists(MediaKind.artist),
  albums(MediaKind.album),
  tracks(MediaKind.track),
  playlists(MediaKind.playlist),
  clips(MediaKind.clip),
  photos(MediaKind.photo),
  photoAlbums(MediaKind.photoAlbum),
  folders(MediaKind.folder),
  other(MediaKind.unknown),
  files(null),
  vod(null),
  catalogs(null);

  bool get isCatalog => this == requestable || this == catalogs;
  bool get isTile => this == files || this == vod;
  bool get rowOnly => isTile || this == people;

  const NgSearchKind(this.mediaKind);

  /// Null for the kinds that are not a kind of title in the library.
  final MediaKind? mediaKind;
}

/// Search across every server (S2 search-global.png). Typing waits [debounce] before searching; queries under
/// [minChars] show nothing; a slower answer for an older query is dropped. Copies of one title on several servers
/// or libraries are joined into one result, and results are split by kind, each kind in the order the source
/// returned it.
class NgGlobalSearch extends ChangeNotifier {
  NgGlobalSearch({required this.source, this.debounce = const Duration(milliseconds: 500), this.minChars = 1});

  /// Replaceable, so the screen can hand over a source built from newer providers.
  NgSearchSource source;
  final Duration debounce;
  final int minChars;

  String _query = '';
  Map<NgSearchKind, List<TitleGroup>> _byKind = const {};
  NgSearchBatch _batch = const NgSearchBatch();
  NgSearchBatch get batch => _batch;
  bool _searching = false;
  bool _failed = false;
  Timer? _timer;
  int _epoch = 0;
  bool _disposed = false;

  String get query => _query;
  bool get isSearching => _searching;
  bool get failed => _failed;

  /// Whether the query is long enough to have been searched.
  bool get hasQuery => _query.trim().length >= minChars;

  /// The results of one kind (titles; the people have [people]).
  List<TitleGroup> of(NgSearchKind kind) => _byKind[kind] ?? const [];

  /// The people found on the servers, best match first.
  List<MediaPerson> get people => _batch.people;

  /// How many results [kind] has, people included.
  int count(NgSearchKind kind) => switch (kind) {
    NgSearchKind.people => people.length,
    NgSearchKind.files => _batch.files.length,
    NgSearchKind.vod => _batch.vod.length,
    _ => of(kind).length,
  };

  List<TitleGroup> get movies => of(NgSearchKind.movies);
  List<TitleGroup> get shows => of(NgSearchKind.shows);
  List<TitleGroup> get collections => of(NgSearchKind.collections);

  /// Every result: movies, then shows, then collections.
  List<TitleGroup> get all => [for (final kind in NgSearchKind.values) ...of(kind)];

  /// The count on the "All" tab.
  int get total {
    var sum = 0;
    for (final kind in NgSearchKind.values) {
      sum += count(kind);
    }
    return sum;
  }

  @override
  void dispose() {
    _disposed = true;
    _cancel(resetSources: true);
    _timer?.cancel();
    super.dispose();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  /// Sets the typed text; searches after [debounce] (at once with [immediate]).
  void setQuery(String text, {bool immediate = false}) {
    _cancel();
    if (text.trim() != _query.trim()) {
      _failed = false;
      _byKind = const {};
      _batch = const NgSearchBatch();
    }
    _query = text;
    _timer?.cancel();
    final epoch = ++_epoch;
    if (!hasQuery) {
      _byKind = const {};
      _batch = const NgSearchBatch();
      _searching = false;
      _failed = false;
      _notify();
      return;
    }
    _searching = true;
    _failed = false;
    _notify();
    if (immediate) {
      unawaited(_run(epoch));
    } else {
      _timer = Timer(debounce, () => unawaited(_run(epoch)));
    }
  }

  void _cancel({bool resetSources = false}) {
    final asked = source;
    if (asked is NgProfileSearchSource) asked.cancel(resetSources: resetSources);
  }

  void resetScope() {
    _cancel(resetSources: true);
    setQuery('');
  }

  Future<void> _run(int epoch) async {
    final term = _query.trim();
    final asked = source;
    bool current() => epoch == _epoch && !_disposed;
    void apply(NgSearchBatch batch) {
      if (!current()) return;
      _batch = batch;
      _byKind = {
        for (final kind in NgSearchKind.values)
          if (kind.mediaKind != null)
            kind: _group([
              for (final item in batch.items)
                if (item.kind == kind.mediaKind) item,
            ]),
        NgSearchKind.requestable: _group(batch.requestable),
        NgSearchKind.catalogs: _group(batch.catalogs),
      };
      _failed = false;
      _notify();
    }

    try {
      if (asked is NgProfileSearchSource) {
        await asked.run(term, apply);
        return;
      }
      final extras = asked is NgSearchExtras ? asked as NgSearchExtras : null;
      List<MediaItem> items = const [], more = const [];
      List<MediaPerson> people = const [];
      bool failed = false;
      void update() => apply(NgSearchBatch(items: items, people: people, requestable: more, partial: failed));
      await Future.wait<void>([
        () async {
          try {
            items = await asked.search(term);
            if (!current()) return;
            update();
            if (extras != null) people = await _best(() => extras.people(term), const <MediaPerson>[]);
          } catch (error) {
            appLogger.w('NG server search failed', error: error);
            failed = true;
          }
          update();
        }(),
        if (extras != null)
          () async {
            more = await _best<List<MediaItem>?>(() => extras.requestable(term), null) ?? const [];
            update();
          }(),
      ]);
      if (current()) _failed = failed && total == 0;
    } catch (error) {
      if (!current()) return;
      appLogger.w('NG global search failed', error: error);
      _byKind = const {};
      _batch = const NgSearchBatch();
      _failed = true;
    } finally {
      if (current()) {
        _searching = false;
        _notify();
      }
    }
  }

  /// [run]'s answer, or [fallback] when it fails: an extra never fails the search.
  static Future<T> _best<T>(Future<T> Function() run, T fallback) async {
    try {
      return await run();
    } catch (error) {
      appLogger.w('NG global search extra failed', error: error);
      return fallback;
    }
  }

  static List<TitleGroup> _group(List<MediaItem> items) => items.isEmpty ? const [] : groupTitles(items);
}
