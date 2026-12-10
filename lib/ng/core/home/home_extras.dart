import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../../../media/library_genre.dart';
import '../../../media/library_query.dart';
import '../../../media/media_filter.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../media/media_library.dart';
import '../../../utils/app_logger.dart';
import 'home_data_port.dart';
import 'home_row.dart';
import 'home_title_key.dart';
import 'seasonal_calendar.dart';

/// Localized titles and formatters for Home v2 extra rows.
@immutable
class HomeExtrasWords {
  final String Function(String title) becauseYouWatched;
  final String Function(String genre) genreForYou;
  final String collections;
  final String topRated;
  final String Function(String windowId) seasonal;
  final String discovery;

  const HomeExtrasWords({
    required this.becauseYouWatched,
    required this.genreForYou,
    required this.collections,
    required this.topRated,
    required this.seasonal,
    required this.discovery,
  });
}

/// Ordered slots of asynchronously loaded Home v2 extra rows.
enum HomeExtraKind {
  becauseYouWatched(30),
  seasonal(40),
  genreA(50),
  collections(60),
  topRated(70),
  genreB(80),
  discovery(1000);

  const HomeExtraKind(this.order);

  /// Slot order relative to base Home rows (KW 0, movies 10, episodes/TV 20, hubs 100+index).
  final int order;
}

/// A loaded extra row paired with its slot kind and sort order.
@immutable
class HomeExtraRow {
  final HomeExtraKind kind;
  final int order;
  final HomeRow row;

  const HomeExtraRow({required this.kind, required this.order, required this.row});
}

class _Cancelled implements Exception {
  const _Cancelled();
}

enum _SlotState { idle, loading, loaded, failed }

class _ExtraSlot {
  _SlotState state = _SlotState.idle;
  HomeRow? row;
  DateTime? loadedAt;
  Future<void>? inFlight;
}

class _TasteProfile {
  final List<MediaItem> history;
  final List<String> topGenres;

  const _TasteProfile({required this.history, required this.topGenres});
}

class _TasteOutcome {
  final _TasteProfile? profile;
  final Object? error;
  final StackTrace? stackTrace;

  const _TasteOutcome.success(this.profile) : error = null, stackTrace = null;
  const _TasteOutcome.failure(this.error, this.stackTrace) : profile = null;
}

const LibraryQuery _historyQuery = LibraryQuery(
  sort: LibrarySort(field: 'lastViewedAt'),
  filters: [
    LibraryFilter(field: MediaFilterField.unwatched, op: LibraryFilterOperator.isNot, values: ['1']),
  ],
  limit: 40,
);

const LibraryQuery _topRatedQuery = LibraryQuery(
  filters: [
    LibraryFilter(field: MediaFilterField.unwatched, values: ['1']),
  ],
  sort: LibrarySort(field: 'rating'),
  limit: 30,
);

const LibraryQuery _discoveryQuery = LibraryQuery(
  filters: [
    LibraryFilter(field: MediaFilterField.unwatched, values: ['1']),
  ],
  sort: LibrarySort(field: 'random'),
  limit: 20,
);

/// Lazily loads and caches Home v2 extra rows with concurrency control and TTL refreshes.
class HomeExtras extends ChangeNotifier {
  final HomeDataPort _port;
  final HomeExtrasWords _words;
  final String _seed;
  final DateTime Function() _clock;
  final SeasonalCalendar _calendar;
  final int _concurrency;
  final Duration _ttl;
  final int _minItems;

  final Map<HomeExtraKind, _ExtraSlot> _slots = {};
  final Queue<void Function()> _pendingStarts = Queue<void Function()>();
  Future<_TasteOutcome>? _tasteFuture;
  int _generation = 0;
  int _activeLoads = 0;
  int _requestCount = 0;
  bool _disposed = false;

  HomeExtras({
    required this._port,
    required this._words,
    required this._seed,
    DateTime Function()? clock,
    this._calendar = const SeasonalCalendar(),
    int concurrency = 3,
    this._ttl = const Duration(hours: 6),
    this._minItems = 6,
  }) : _clock = clock ?? DateTime.now,
       _concurrency = math.max(1, concurrency);

  int? get _defaultMinItemsOverride => _minItems == 6 ? null : _minItems;

  /// Planned extra row kinds for the current date; includes [HomeExtraKind.seasonal] only during an active window.
  List<HomeExtraKind> get plan {
    final hasSeason = _calendar.activeOn(_clock()) != null;
    return [
      HomeExtraKind.becauseYouWatched,
      if (hasSeason) HomeExtraKind.seasonal,
      HomeExtraKind.genreA,
      HomeExtraKind.collections,
      HomeExtraKind.topRated,
      HomeExtraKind.genreB,
      HomeExtraKind.discovery,
    ];
  }

  /// Loaded extra rows meeting their minimum item count, in [plan] order.
  List<HomeExtraRow> get rows {
    final result = <HomeExtraRow>[];
    for (final kind in plan) {
      final row = _slots[kind]?.row;
      if (row == null || row.items.length < row.minItems) continue;
      result.add(HomeExtraRow(kind: kind, order: kind.order, row: row));
    }
    return result;
  }

  /// Whether any planned row is loading.
  bool get isAnyLoading => _slots.values.any((slot) => slot.state == _SlotState.loading);

  /// Whether [kind] is currently loading or queued to load.
  bool isLoading(HomeExtraKind kind) => _slots[kind]?.state == _SlotState.loading;

  /// Number of [HomeDataPort] calls made since construction or the last [reset].
  int get requestCount => _requestCount;

  /// Starts loading the first [upTo] planned kinds that are idle or past their TTL, completing when they finish.
  Future<void> ensureLoaded(int upTo) {
    if (_disposed || upTo <= 0) return Future<void>.value();

    final planned = plan;
    final limit = math.min(upTo, planned.length);
    final now = _clock();
    final generation = _generation;

    final futures = <Future<void>>[];
    final toStart = <void Function()>[];
    var stateChanged = false;

    for (var i = 0; i < limit; i++) {
      final kind = planned[i];
      final slot = _slots.putIfAbsent(kind, _ExtraSlot.new);

      switch (slot.state) {
        case _SlotState.loading:
          final inFlight = slot.inFlight;
          if (inFlight != null) futures.add(inFlight);
        case _SlotState.failed:
          break;
        case _SlotState.loaded:
          final loadedAt = slot.loadedAt;
          if (loadedAt == null || now.difference(loadedAt) >= _ttl) {
            final completer = Completer<void>();
            slot.state = _SlotState.loading;
            slot.inFlight = completer.future;
            stateChanged = true;
            futures.add(completer.future);
            toStart.add(_makeStarter(kind, generation, completer));
          }
        case _SlotState.idle:
          final completer = Completer<void>();
          slot.state = _SlotState.loading;
          slot.inFlight = completer.future;
          stateChanged = true;
          futures.add(completer.future);
          toStart.add(_makeStarter(kind, generation, completer));
      }
    }

    if (stateChanged) {
      _notify();
    }

    for (final start in toStart) {
      if (_activeLoads < _concurrency) {
        start();
      } else {
        _pendingStarts.add(start);
      }
    }

    if (futures.isEmpty) return Future<void>.value();
    return Future.wait(futures).then((_) {});
  }

  /// Drops all cached rows, watch-history taste, failed/loading state, and request counts.
  void reset() {
    final hadState = _slots.isNotEmpty || _tasteFuture != null || _requestCount > 0 || _pendingStarts.isNotEmpty;
    _generation++;
    _activeLoads = 0;
    final pending = _pendingStarts.toList();
    _pendingStarts.clear();
    for (final start in pending) {
      start();
    }
    _slots.clear();
    _tasteFuture = null;
    _requestCount = 0;
    if (hadState) {
      _notify();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    _activeLoads = 0;
    final pending = _pendingStarts.toList();
    _pendingStarts.clear();
    for (final start in pending) {
      start();
    }
    super.dispose();
  }

  void Function() _makeStarter(HomeExtraKind kind, int generation, Completer<void> completer) {
    return () {
      if (_disposed || generation != _generation) {
        if (!completer.isCompleted) completer.complete();
        return;
      }
      _activeLoads++;
      unawaited(_runKind(kind, generation, completer));
    };
  }

  Future<void> _runKind(HomeExtraKind kind, int generation, Completer<void> completer) async {
    try {
      final row = await _loadKind(kind, generation);
      if (!_disposed && generation == _generation) {
        final slot = _slots[kind];
        if (slot != null) {
          slot.row = row;
          slot.loadedAt = _clock();
          slot.state = _SlotState.loaded;
          slot.inFlight = null;
        }
        _notify();
      }
    } on _Cancelled {
      // Dropped by reset() or dispose().
    } catch (error, stackTrace) {
      appLogger.w('HomeExtras failed to load ${kind.name}', error: error, stackTrace: stackTrace);
      if (!_disposed && generation == _generation) {
        final slot = _slots[kind];
        if (slot != null) {
          slot.state = _SlotState.failed;
          slot.inFlight = null;
        }
        _notify();
      }
    } finally {
      if (!_disposed && generation == _generation) {
        _activeLoads--;
        _drainQueue();
      }
      if (!completer.isCompleted) {
        completer.complete();
      }
    }
  }

  void _drainQueue() {
    while (_activeLoads < _concurrency && _pendingStarts.isNotEmpty) {
      final next = _pendingStarts.removeFirst();
      next();
    }
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  Future<List<MediaItem>> _portItems(MediaLibrary library, LibraryQuery query, int generation) {
    if (_disposed || generation != _generation) throw const _Cancelled();
    _requestCount++;
    return _port.items(library, query);
  }

  Future<List<MediaItem>> _portRelated(MediaItem seed, int generation, {int count = 24}) {
    if (_disposed || generation != _generation) throw const _Cancelled();
    _requestCount++;
    return _port.related(seed, count: count);
  }

  Future<List<LibraryGenre>> _portGenres(MediaLibrary library, int generation) {
    if (_disposed || generation != _generation) throw const _Cancelled();
    _requestCount++;
    return _port.genres(library);
  }

  Future<List<MediaItem>> _portCollections(MediaLibrary library, int generation, {int size = 40}) {
    if (_disposed || generation != _generation) throw const _Cancelled();
    _requestCount++;
    return _port.collections(library, size: size);
  }

  Future<List<MediaItem>> _portCollectionItems(MediaItem collection, int generation, {int size = 30}) {
    if (_disposed || generation != _generation) throw const _Cancelled();
    _requestCount++;
    return _port.collectionItems(collection, size: size);
  }

  List<MediaLibrary> _allLibraries() {
    final seen = <String>{};
    final libraries = <MediaLibrary>[];
    for (final lib in [..._port.movieLibraries, ..._port.showLibraries]) {
      if (seen.add(lib.globalKey)) {
        libraries.add(lib);
      }
    }
    return libraries;
  }

  Future<_TasteProfile> _ensureTaste(int generation) async {
    if (_disposed || generation != _generation) throw const _Cancelled();
    final future = _tasteFuture ??= _fetchTaste(generation);
    final outcome = await future;
    if (_disposed || generation != _generation) throw const _Cancelled();
    if (outcome.error != null) {
      Error.throwWithStackTrace(outcome.error!, outcome.stackTrace!);
    }
    return outcome.profile!;
  }

  Future<_TasteOutcome> _fetchTaste(int generation) async {
    try {
      final history = <MediaItem>[];
      final seenGlobalKeys = <String>{};
      for (final lib in _allLibraries()) {
        final batch = await _portItems(lib, _historyQuery, generation);
        for (final item in batch) {
          if (seenGlobalKeys.add(item.globalKey)) {
            history.add(item);
          }
        }
      }

      final counts = <String, int>{};
      for (final item in history) {
        final genres = item.genres;
        if (genres == null) continue;
        for (final raw in genres) {
          final key = raw.trim().toLowerCase();
          if (key.isEmpty) continue;
          counts[key] = (counts[key] ?? 0) + 1;
        }
      }

      final ranked = counts.entries.toList()
        ..sort((a, b) {
          final countCmp = b.value.compareTo(a.value);
          if (countCmp != 0) return countCmp;
          return a.key.compareTo(b.key);
        });
      final topGenres = [for (final entry in ranked.take(3)) entry.key];

      return _TasteOutcome.success(_TasteProfile(history: history, topGenres: topGenres));
    } on _Cancelled {
      return const _TasteOutcome.success(_TasteProfile(history: [], topGenres: []));
    } catch (error, stackTrace) {
      return _TasteOutcome.failure(error, stackTrace);
    }
  }

  Future<HomeRow?> _loadKind(HomeExtraKind kind, int generation) => switch (kind) {
    HomeExtraKind.becauseYouWatched => _loadBecauseYouWatched(generation),
    HomeExtraKind.seasonal => _loadSeasonal(generation),
    HomeExtraKind.genreA => _loadGenre(generation, offset: 0),
    HomeExtraKind.collections => _loadCollections(generation),
    HomeExtraKind.topRated => _loadTopRated(generation),
    HomeExtraKind.genreB => _loadGenre(generation, offset: 1),
    HomeExtraKind.discovery => _loadDiscovery(generation),
  };

  Future<HomeRow?> _loadBecauseYouWatched(int generation) async {
    final taste = await _ensureTaste(generation);
    MediaItem? seed;
    for (final item in taste.history) {
      if (item.kind != MediaKind.movie && item.kind != MediaKind.show) continue;
      if (seed == null) {
        seed = item;
      } else {
        final itemTs = item.lastViewedAt;
        final seedTs = seed.lastViewedAt;
        if (itemTs != null && (seedTs == null || itemTs > seedTs)) {
          seed = item;
        }
      }
    }
    if (seed == null) return null;

    final related = await _portRelated(seed, generation);
    final seen = <String>{homeTitleKey(seed)};
    final items = <MediaItem>[];
    for (final item in related) {
      if (item.isWatched) continue;
      if (!seen.add(homeTitleKey(item))) continue;
      items.add(item);
      if (items.length >= 24) break;
    }
    if (items.isEmpty) return null;

    return HomeRow(
      id: 'byw:${seed.globalKey}',
      kind: HomeRowKind.becauseYouWatched,
      title: _words.becauseYouWatched(seed.displayTitle),
      shape: HomeCardShape.poster,
      items: items,
      minItemsOverride: _defaultMinItemsOverride,
    );
  }

  Future<HomeRow?> _loadGenre(int generation, {required int offset}) async {
    final taste = await _ensureTaste(generation);
    final top = taste.topGenres;
    if (top.isEmpty || (offset > 0 && top.length < 2)) return null;

    final d = _localDaysSinceEpoch(_clock()) + _stableHash31(_seed);
    final targetKey = top[(d + offset) % top.length];

    final seen = <String>{};
    final collected = <MediaItem>[];
    String? matchedTitle;

    Future<void> collectFrom(List<MediaLibrary> libraries) async {
      for (final lib in libraries) {
        if (collected.length >= 24) return;
        final libraryGenres = await _portGenres(lib, generation);
        LibraryGenre? match;
        for (final genre in libraryGenres) {
          if (genre.title.trim().toLowerCase() == targetKey) {
            match = genre;
            break;
          }
        }
        if (match == null) continue;
        matchedTitle ??= match.title;
        final query = LibraryQuery(
          filters: [
            LibraryFilter(field: MediaFilterField.genre, values: [match.filterValue]),
            const LibraryFilter(field: MediaFilterField.unwatched, values: ['1']),
          ],
          sort: const LibrarySort(field: 'rating'),
          limit: 30,
        );
        final batch = await _portItems(lib, query, generation);
        for (final item in batch) {
          if (!seen.add(homeTitleKey(item))) continue;
          collected.add(item);
          if (collected.length >= 24) return;
        }
      }
    }

    await collectFrom(_port.movieLibraries);
    if (collected.length < _minItems) {
      await collectFrom(_port.showLibraries);
    }

    if (matchedTitle == null || collected.isEmpty) return null;

    return HomeRow(
      id: 'genre:$targetKey',
      kind: HomeRowKind.genre,
      title: _words.genreForYou(matchedTitle!),
      shape: HomeCardShape.poster,
      items: collected,
      minItemsOverride: _defaultMinItemsOverride,
    );
  }

  Future<HomeRow?> _loadSeasonal(int generation) async {
    final window = _calendar.activeOn(_clock());
    if (window == null) return null;

    final seen = <String>{};
    final collected = <MediaItem>[];

    void addBatch(List<MediaItem> batch) {
      for (final item in batch) {
        if (!seen.add(homeTitleKey(item))) continue;
        collected.add(item);
        if (collected.length >= 24) return;
      }
    }

    // (a) Movie libraries' collections whose title matches the active window.
    for (final lib in _port.movieLibraries) {
      if (collected.length >= 24) break;
      final cols = await _portCollections(lib, generation);
      for (final col in cols) {
        if (collected.length >= 24) break;
        final title = col.title;
        if (title == null || !seasonalTextMatches(title, window.keywords)) continue;
        final items = await _portCollectionItems(col, generation);
        addBatch(items);
      }
    }

    // (b) Fallback when under threshold: a matching genre in movie libraries.
    if (collected.length < _minItems) {
      for (final lib in _port.movieLibraries) {
        if (collected.length >= 24) break;
        final libraryGenres = await _portGenres(lib, generation);
        LibraryGenre? match;
        for (final genre in libraryGenres) {
          if (seasonalTextMatches(genre.title, window.keywords)) {
            match = genre;
            break;
          }
        }
        if (match == null) continue;
        final items = await _portItems(
          lib,
          LibraryQuery(
            filters: [
              LibraryFilter(field: MediaFilterField.genre, values: [match.filterValue]),
            ],
            limit: 30,
          ),
          generation,
        );
        addBatch(items);
      }
    }

    // (c) Fallback when still under threshold: library search with the window's first keyword.
    if (collected.length < _minItems && window.keywords.isNotEmpty) {
      final query = LibraryQuery(search: window.keywords.first, limit: 30);
      for (final lib in _port.movieLibraries) {
        if (collected.length >= 24) break;
        final items = await _portItems(lib, query, generation);
        addBatch(items);
      }
    }

    if (collected.isEmpty) return null;

    return HomeRow(
      id: 'seasonal:${window.id}',
      kind: HomeRowKind.seasonal,
      title: _words.seasonal(window.id),
      shape: HomeCardShape.poster,
      items: collected,
      minItemsOverride: _defaultMinItemsOverride,
    );
  }

  Future<HomeRow?> _loadCollections(int generation) async {
    final seen = <String>{};
    final eligible = <MediaItem>[];

    for (final lib in _allLibraries()) {
      final cols = await _portCollections(lib, generation);
      for (final col in cols) {
        final knownCount = col.childCount ?? col.leafCount;
        if (knownCount != null && knownCount < 2) continue;
        if (!seen.add(homeTitleKey(col))) continue;
        eligible.add(col);
      }
    }

    if (eligible.isEmpty) return null;

    final activeWindow = _calendar.activeOn(_clock());
    final ordered = activeWindow == null
        ? eligible
        : [
            for (final col in eligible)
              if (seasonalItemMatches(col, activeWindow)) col,
            for (final col in eligible)
              if (!seasonalItemMatches(col, activeWindow)) col,
          ];
    final capped = ordered.length <= 12 ? ordered : ordered.sublist(0, 12);

    return HomeRow(
      id: 'collections',
      kind: HomeRowKind.collections,
      title: _words.collections,
      shape: HomeCardShape.collection,
      items: capped,
      minItemsOverride: 3,
    );
  }

  Future<HomeRow?> _loadTopRated(int generation) async {
    final collected = <(int, MediaItem)>[];
    var order = 0;

    for (final lib in _port.movieLibraries) {
      final batch = await _portItems(lib, _topRatedQuery, generation);
      for (final item in batch) {
        if (item.rating != null && item.rating! < 7.0) continue;
        collected.add((order++, item));
      }
    }

    if (collected.isEmpty) return null;

    collected.sort((a, b) {
      final ratingA = a.$2.rating;
      final ratingB = b.$2.rating;
      if (ratingA != ratingB) {
        if (ratingA == null) return 1;
        if (ratingB == null) return -1;
        return ratingB.compareTo(ratingA);
      }
      return a.$1.compareTo(b.$1);
    });

    final seen = <String>{};
    final items = <MediaItem>[];
    for (final entry in collected) {
      if (!seen.add(homeTitleKey(entry.$2))) continue;
      items.add(entry.$2);
      if (items.length >= 24) break;
    }

    if (items.isEmpty) return null;

    return HomeRow(
      id: 'top-rated',
      kind: HomeRowKind.topRated,
      title: _words.topRated,
      shape: HomeCardShape.poster,
      items: items,
      minItemsOverride: _defaultMinItemsOverride,
    );
  }

  Future<HomeRow?> _loadDiscovery(int generation) async {
    final lists = <List<MediaItem>>[];
    for (final lib in _allLibraries()) {
      final batch = await _portItems(lib, _discoveryQuery, generation);
      if (batch.isNotEmpty) {
        lists.add(batch);
      }
    }

    if (lists.isEmpty) return null;

    final seen = <String>{};
    final items = <MediaItem>[];
    var index = 0;
    while (items.length < 24) {
      var progressed = false;
      for (final list in lists) {
        if (index >= list.length) continue;
        progressed = true;
        final item = list[index];
        if (seen.add(homeTitleKey(item))) {
          items.add(item);
          if (items.length >= 24) break;
        }
      }
      if (!progressed) break;
      index++;
    }

    if (items.isEmpty) return null;

    return HomeRow(
      id: 'discovery',
      kind: HomeRowKind.discovery,
      title: _words.discovery,
      shape: HomeCardShape.poster,
      items: items,
      minItemsOverride: _defaultMinItemsOverride,
    );
  }
}

int _localDaysSinceEpoch(DateTime moment) {
  final local = moment.toLocal();
  return DateTime.utc(local.year, local.month, local.day).millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
}

int _stableHash31(String input) {
  var hash = 0x811c9dc5;
  for (final unit in input.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  hash ^= hash >> 16;
  hash = (hash * 0x85ebca6b) & 0xffffffff;
  hash ^= hash >> 13;
  hash = (hash * 0xc2b2ae35) & 0xffffffff;
  hash ^= hash >> 16;
  return hash & 0x7fffffff;
}
