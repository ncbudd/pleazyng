import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/library_genre.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_filter.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/ng/core/home/home_data_port.dart';
import 'package:plezy/ng/core/home/home_extras.dart';
import 'package:plezy/ng/core/home/home_row.dart';

import '../../../test_helpers/media_items.dart';

const _moviesLib = MediaLibrary(
  id: 'lib-movies',
  backend: MediaBackend.plex,
  title: 'Movies',
  kind: MediaKind.movie,
  serverId: 's1',
);

const _movies4kLib = MediaLibrary(
  id: 'lib-movies-4k',
  backend: MediaBackend.plex,
  title: '4K Movies',
  kind: MediaKind.movie,
  serverId: 's1',
);

const _showsLib = MediaLibrary(
  id: 'lib-shows',
  backend: MediaBackend.plex,
  title: 'TV Shows',
  kind: MediaKind.show,
  serverId: 's1',
);

final _words = HomeExtrasWords(
  becauseYouWatched: (title) => 'Because you watched $title',
  genreForYou: (genre) => '$genre for you',
  collections: 'Collections',
  topRated: 'Top rated',
  seasonal: (windowId) => 'Seasonal: $windowId',
  discovery: 'Discovery',
);

MediaItem _movie(
  String id, {
  String? title,
  double? rating,
  int? lastViewedAt,
  int? viewCount,
  List<String>? genres,
  String? guid,
}) => testMediaItem(
  id: id,
  kind: MediaKind.movie,
  title: title ?? 'Movie $id',
  rating: rating,
  lastViewedAt: lastViewedAt,
  viewCount: viewCount,
  genres: genres,
  guid: guid,
  serverId: 's1',
);

MediaItem _show(
  String id, {
  String? title,
  int? lastViewedAt,
  int? viewCount,
  int? leafCount,
  int? viewedLeafCount,
  List<String>? genres,
}) => testMediaItem(
  id: id,
  kind: MediaKind.show,
  title: title ?? 'Show $id',
  lastViewedAt: lastViewedAt,
  viewCount: viewCount,
  leafCount: leafCount,
  viewedLeafCount: viewedLeafCount,
  genres: genres,
  serverId: 's1',
);

MediaItem _collection(String id, {required String title, int? childCount, int? leafCount, List<String>? labels}) =>
    testMediaItem(
      id: id,
      kind: MediaKind.collection,
      title: title,
      childCount: childCount,
      leafCount: leafCount,
      labels: labels,
      serverId: 's1',
    );

class _PortCall {
  final String method;
  final String target;
  final LibraryQuery? query;

  const _PortCall(this.method, this.target, [this.query]);
}

class _FakeHomeDataPort implements HomeDataPort {
  _FakeHomeDataPort({List<MediaLibrary>? movieLibraries, List<MediaLibrary>? showLibraries})
    : movieLibraries = movieLibraries ?? const [_moviesLib],
      showLibraries = showLibraries ?? const [_showsLib];

  @override
  final List<MediaLibrary> movieLibraries;

  @override
  final List<MediaLibrary> showLibraries;

  final List<_PortCall> calls = [];
  int activeCalls = 0;
  int maxConcurrentCalls = 0;

  Future<List<MediaItem>> Function(MediaLibrary library, LibraryQuery query)? onItems;
  Future<List<MediaItem>> Function(MediaItem seed, int count)? onRelated;
  Future<List<LibraryGenre>> Function(MediaLibrary library)? onGenres;
  Future<List<MediaItem>> Function(MediaLibrary library, int size)? onCollections;
  Future<List<MediaItem>> Function(MediaItem collection, int size)? onCollectionItems;

  Future<T> _track<T>(String method, String target, Future<T> Function() run, [LibraryQuery? query]) async {
    calls.add(_PortCall(method, target, query));
    activeCalls++;
    maxConcurrentCalls = math.max(maxConcurrentCalls, activeCalls);
    try {
      return await run();
    } finally {
      activeCalls--;
    }
  }

  @override
  Future<List<MediaItem>> items(MediaLibrary library, LibraryQuery query) =>
      _track('items', library.id, () => onItems?.call(library, query) ?? Future.value(const []), query);

  @override
  Future<List<MediaItem>> related(MediaItem seed, {int count = 24}) =>
      _track('related', seed.id, () => onRelated?.call(seed, count) ?? Future.value(const []));

  @override
  Future<List<LibraryGenre>> genres(MediaLibrary library) =>
      _track('genres', library.id, () => onGenres?.call(library) ?? Future.value(const []));

  @override
  Future<List<MediaItem>> collections(MediaLibrary library, {int size = 40}) =>
      _track('collections', library.id, () => onCollections?.call(library, size) ?? Future.value(const []));

  @override
  Future<List<MediaItem>> collectionItems(MediaItem collection, {int size = 30}) => _track(
    'collectionItems',
    collection.id,
    () => onCollectionItems?.call(collection, size) ?? Future.value(const []),
  );
}

bool _isHistoryQuery(LibraryQuery q) =>
    q.sort?.field == 'lastViewedAt' &&
    q.filters.any((f) => f.field == MediaFilterField.unwatched && f.op == LibraryFilterOperator.isNot);

bool _isTopRatedQuery(LibraryQuery q) =>
    q.sort?.field == 'rating' &&
    q.filters.length == 1 &&
    q.filters.first.field == MediaFilterField.unwatched &&
    q.filters.first.op == LibraryFilterOperator.is_;

bool _isDiscoveryQuery(LibraryQuery q) =>
    q.sort?.field == 'random' &&
    q.filters.any((f) => f.field == MediaFilterField.unwatched && f.op == LibraryFilterOperator.is_);

String? _genreFilterValue(LibraryQuery q) {
  for (final f in q.filters) {
    if (f.field == MediaFilterField.genre && f.values.isNotEmpty) {
      return f.values.first;
    }
  }
  return null;
}

_FakeHomeDataPort _populatedPort() {
  final port = _FakeHomeDataPort();
  port.onItems = (lib, query) async {
    if (_isHistoryQuery(query)) {
      if (lib.id == _moviesLib.id) {
        return [
          _movie('hist-m1', title: 'Dune', lastViewedAt: 2000, viewCount: 1, genres: ['Sci-Fi', 'Adventure']),
          _movie('hist-m2', title: 'Arrival', lastViewedAt: 1500, viewCount: 1, genres: ['Sci-Fi', 'Drama']),
          _movie('hist-m3', title: 'Superbad', lastViewedAt: 1200, viewCount: 1, genres: ['Comedy']),
        ];
      }
      return [
        _show('hist-s1', title: 'Severance', lastViewedAt: 1800, viewCount: 1, genres: ['Sci-Fi', 'Drama']),
        _show('hist-s2', title: 'Ted Lasso', lastViewedAt: 1100, viewCount: 1, genres: ['Comedy']),
      ];
    }
    final genreVal = _genreFilterValue(query);
    if (genreVal != null) {
      return [for (var i = 1; i <= 8; i++) _movie('$genreVal-$i', rating: 8.5 - i * 0.1)];
    }
    if (_isTopRatedQuery(query)) {
      return [for (var i = 1; i <= 8; i++) _movie('top-$i', rating: 9.0 - i * 0.1)];
    }
    if (_isDiscoveryQuery(query)) {
      return [for (var i = 1; i <= 8; i++) _movie('disc-${lib.id}-$i')];
    }
    return const [];
  };
  port.onRelated = (seed, count) async => [for (var i = 1; i <= 8; i++) _movie('rel-$i')];
  port.onGenres = (lib) async => const [
    LibraryGenre(title: 'Sci-Fi', filterValue: 'g-scifi'),
    LibraryGenre(title: 'Drama', filterValue: 'g-drama'),
    LibraryGenre(title: 'Comedy', filterValue: 'g-comedy'),
  ];
  port.onCollections = (lib, size) async {
    if (lib.id == _moviesLib.id) {
      return [
        _collection('col-regular-1', title: 'Marvel Universe', childCount: 10),
        _collection('col-xmas', title: 'Christmas Classics', childCount: 8),
        _collection('col-regular-2', title: 'Star Wars', childCount: 9),
      ];
    }
    return [_collection('col-tv', title: 'HBO Drama', childCount: 5)];
  };
  port.onCollectionItems = (col, size) async => [for (var i = 1; i <= 7; i++) _movie('season-$i')];
  return port;
}

void main() {
  group('HomeExtras', () {
    test('plan includes seasonal on Dec 10 and omits seasonal on Mar 10', () {
      var now = DateTime(2026, 12, 10, 12);
      final extras = HomeExtras(port: _FakeHomeDataPort(), words: _words, seed: 'p1', clock: () => now);

      expect(extras.plan, [
        HomeExtraKind.becauseYouWatched,
        HomeExtraKind.seasonal,
        HomeExtraKind.genreA,
        HomeExtraKind.collections,
        HomeExtraKind.topRated,
        HomeExtraKind.genreB,
        HomeExtraKind.discovery,
      ]);

      now = DateTime(2026, 3, 10, 12);
      expect(extras.plan, [
        HomeExtraKind.becauseYouWatched,
        HomeExtraKind.genreA,
        HomeExtraKind.collections,
        HomeExtraKind.topRated,
        HomeExtraKind.genreB,
        HomeExtraKind.discovery,
      ]);
    });

    test('ensureLoaded(3) starts only the first three and enforces concurrency cap', () async {
      final gates = <String, Completer<void>>{};
      Future<void> waitOn(String key) => gates.putIfAbsent(key, Completer<void>.new).future;

      final port = _FakeHomeDataPort();
      port.onItems = (lib, query) async {
        if (_isHistoryQuery(query)) {
          await waitOn('history-${lib.id}');
          return [
            _movie('h1', lastViewedAt: 100, viewCount: 1, genres: ['Sci-Fi', 'Drama']),
            _movie('h2', lastViewedAt: 90, viewCount: 1, genres: ['Comedy']),
          ];
        }
        if (_isTopRatedQuery(query)) {
          await waitOn('topRated');
          return [for (var i = 1; i <= 7; i++) _movie('top-$i', rating: 8.5)];
        }
        if (_isDiscoveryQuery(query)) {
          await waitOn('discovery-${lib.id}');
          return [for (var i = 1; i <= 7; i++) _movie('disc-${lib.id}-$i')];
        }
        return [for (var i = 1; i <= 7; i++) _movie('g-$i')];
      };
      port.onRelated = (seed, count) async {
        await waitOn('related');
        return [for (var i = 1; i <= 7; i++) _movie('rel-$i')];
      };
      port.onGenres = (lib) async => const [
        LibraryGenre(title: 'Sci-Fi', filterValue: 'scifi'),
        LibraryGenre(title: 'Drama', filterValue: 'drama'),
        LibraryGenre(title: 'Comedy', filterValue: 'comedy'),
      ];
      port.onCollections = (lib, size) async {
        await waitOn('collections-${lib.id}');
        return [
          _collection('c1', title: 'Col 1', childCount: 5),
          _collection('c2', title: 'Col 2', childCount: 5),
          _collection('c3', title: 'Col 3', childCount: 5),
        ];
      };

      final extras = HomeExtras(
        port: port,
        words: _words,
        seed: 'p1',
        clock: () => DateTime(2026, 3, 10),
        concurrency: 3,
      );

      // Mar 10 plan: byw, genreA, collections, topRated, genreB, discovery
      final firstThree = extras.ensureLoaded(3);
      expect(extras.isLoading(HomeExtraKind.becauseYouWatched), isTrue);
      expect(extras.isLoading(HomeExtraKind.genreA), isTrue);
      expect(extras.isLoading(HomeExtraKind.collections), isTrue);
      expect(extras.isLoading(HomeExtraKind.topRated), isFalse);
      expect(extras.isLoading(HomeExtraKind.genreB), isFalse);
      expect(extras.isLoading(HomeExtraKind.discovery), isFalse);
      expect(port.maxConcurrentCalls, lessThanOrEqualTo(3));

      // Queue remaining kinds while first three are still gated; max concurrency stays <= 3.
      final allSix = extras.ensureLoaded(6);
      await Future<void>.delayed(Duration.zero);
      expect(port.maxConcurrentCalls, lessThanOrEqualTo(3));
      expect(gates.containsKey('topRated'), isFalse);

      // Release all gates in waves.
      while (gates.values.any((c) => !c.isCompleted)) {
        for (final completer in gates.values.toList()) {
          if (!completer.isCompleted) completer.complete();
        }
        await Future<void>.delayed(Duration.zero);
      }

      await firstThree;
      await allSix;
      expect(port.maxConcurrentCalls, lessThanOrEqualTo(3));
      expect(extras.rows, hasLength(6));
    });

    test('becauseYouWatched selects newest movie/show seed and filters watched and seed title', () async {
      final port = _FakeHomeDataPort();
      port.onItems = (lib, query) async {
        if (_isHistoryQuery(query) && lib.id == _moviesLib.id) {
          return [
            testMediaItem(
              id: 'ep-newest',
              kind: MediaKind.episode,
              title: 'Latest Ep',
              grandparentTitle: 'Ignored Show',
              lastViewedAt: 9999,
              viewCount: 1,
              serverId: 's1',
            ),
            _movie('m-older', title: 'Older Movie', lastViewedAt: 1000, viewCount: 1),
            _movie('m-newest', title: 'Blade Runner', lastViewedAt: 5000, viewCount: 1, guid: 'plex://movie/br'),
          ];
        }
        return const [];
      };
      port.onRelated = (seed, count) async => [
        _movie('dup-seed', title: 'Blade Runner 4K', guid: 'plex://movie/br'),
        _movie('already-watched', title: 'Watched', viewCount: 2),
        for (var i = 1; i <= 30; i++) _movie('pick-$i'),
      ];

      final extras = HomeExtras(port: port, words: _words, seed: 'p1', clock: () => DateTime(2026, 3, 10));
      await extras.ensureLoaded(1);

      expect(extras.rows, hasLength(1));
      final entry = extras.rows.single;
      expect(entry.kind, HomeExtraKind.becauseYouWatched);
      expect(entry.order, 30);
      expect(entry.row.id, 'byw:s1:m-newest');
      expect(entry.row.title, 'Because you watched Blade Runner');
      expect(entry.row.kind, HomeRowKind.becauseYouWatched);
      expect(entry.row.shape, HomeCardShape.poster);
      expect(entry.row.items, hasLength(24));
      expect(entry.row.items.any((i) => i.id == 'dup-seed' || i.id == 'already-watched'), isFalse);
    });

    test('genre rotation is stable per day+seed, changes next day, and genreB != genreA', () async {
      Future<(String, String)> loadPair(DateTime day, String seed) async {
        final extras = HomeExtras(port: _populatedPort(), words: _words, seed: seed, clock: () => day);
        await extras.ensureLoaded(6);
        final byKind = {for (final r in extras.rows) r.kind: r.row};
        return (byKind[HomeExtraKind.genreA]!.id, byKind[HomeExtraKind.genreB]!.id);
      }

      final day1Morning = await loadPair(DateTime(2026, 3, 10, 8, 0), 'profile-alpha');
      final day1Evening = await loadPair(DateTime(2026, 3, 10, 23, 30), 'profile-alpha');
      final day2 = await loadPair(DateTime(2026, 3, 11, 8, 0), 'profile-alpha');

      expect(day1Morning.$1, isNot(day1Morning.$2));
      expect(day1Evening, day1Morning);
      expect(day2.$1, isNot(day1Morning.$1));
      expect(day2.$1, isNot(day2.$2));
    });

    test('rows under minItems (6) are hidden while collections shows from 3 and puts seasonal first', () async {
      final port = _FakeHomeDataPort();
      port.onItems = (lib, query) async {
        if (_isHistoryQuery(query) && lib.id == _moviesLib.id) {
          return [
            _movie('seed', title: 'Seed', lastViewedAt: 100, viewCount: 1, genres: ['Action']),
          ];
        }
        if (_isTopRatedQuery(query)) {
          return [for (var i = 1; i <= 5; i++) _movie('top-$i', rating: 8.5)];
        }
        return [for (var i = 1; i <= 4; i++) _movie('few-$i')];
      };
      port.onRelated = (seed, count) async => [for (var i = 1; i <= 5; i++) _movie('rel-$i')];
      port.onGenres = (lib) async => const [LibraryGenre(title: 'Action', filterValue: 'act')];
      port.onCollections = (lib, size) async {
        if (lib.id != _moviesLib.id) return const [];
        return [
          _collection('c-tiny-child', title: 'Too Small', childCount: 1),
          _collection('c-tiny-leaf', title: 'Tiny Leaf', leafCount: 1),
          _collection('c-regular-1', title: 'Pixar', childCount: 12),
          _collection('c-unknown', title: 'Unknown Count'),
          _collection('c-xmas', title: 'Holiday Favorites', childCount: 4),
        ];
      };

      final extras = HomeExtras(port: port, words: _words, seed: 'p1', clock: () => DateTime(2026, 12, 10));
      await extras.ensureLoaded(7);

      expect(extras.rows.map((r) => r.kind).toList(), [HomeExtraKind.collections]);
      final cols = extras.rows.single;
      expect(cols.order, 60);
      expect(cols.row.id, 'collections');
      expect(cols.row.kind, HomeRowKind.collections);
      expect(cols.row.shape, HomeCardShape.collection);
      expect(cols.row.minItemsOverride, 3);
      expect(cols.row.items.map((c) => c.id).toList(), ['c-xmas', 'c-regular-1', 'c-unknown']);
    });

    test('topRated merges higher rating first across movie libraries and drops rating < 7.0', () async {
      final port = _FakeHomeDataPort(movieLibraries: const [_moviesLib, _movies4kLib], showLibraries: const []);
      port.onItems = (lib, query) async {
        if (_isTopRatedQuery(query)) {
          if (lib.id == _moviesLib.id) {
            return [
              _movie('m-low', rating: 6.9),
              _movie('m-70', rating: 7.0),
              _movie('m-85', rating: 8.5),
              _movie('m-null'),
              _movie('m-75', rating: 7.5),
            ];
          }
          return [
            _movie('m-92', rating: 9.2),
            _movie('m-80', rating: 8.0),
            _movie('m-65', rating: 6.5),
            _movie('m-78', rating: 7.8),
          ];
        }
        return const [];
      };

      final extras = HomeExtras(port: port, words: _words, seed: 'p1', clock: () => DateTime(2026, 3, 10));
      await extras.ensureLoaded(6);

      final topRated = extras.rows.singleWhere((r) => r.kind == HomeExtraKind.topRated);
      expect(topRated.order, 70);
      expect(topRated.row.id, 'top-rated');
      expect(topRated.row.title, 'Top rated');
      expect(topRated.row.items.map((i) => i.id).toList(), ['m-92', 'm-85', 'm-80', 'm-78', 'm-75', 'm-70', 'm-null']);
    });

    test('discovery interleaves libraries and always orders last at 1000', () async {
      final port = _populatedPort();
      final extras = HomeExtras(port: port, words: _words, seed: 'p1', clock: () => DateTime(2026, 12, 10));
      await extras.ensureLoaded(7);

      expect(extras.rows.last.kind, HomeExtraKind.discovery);
      expect(extras.rows.last.order, 1000);
      final discoveryRow = extras.rows.last.row;
      expect(discoveryRow.id, 'discovery');
      expect(discoveryRow.kind, HomeRowKind.discovery);
      expect(discoveryRow.items.take(4).map((i) => i.id).toList(), [
        'disc-lib-movies-1',
        'disc-lib-shows-1',
        'disc-lib-movies-2',
        'disc-lib-shows-2',
      ]);
    });

    test('a throwing call fails only its kind and is not retried in the same session', () async {
      var relatedAttempts = 0;
      final port = _populatedPort();
      port.onRelated = (seed, count) async {
        relatedAttempts++;
        throw StateError('related endpoint down');
      };

      final extras = HomeExtras(port: port, words: _words, seed: 'p1', clock: () => DateTime(2026, 3, 10));
      await extras.ensureLoaded(6);

      expect(relatedAttempts, 1);
      expect(extras.rows.any((r) => r.kind == HomeExtraKind.becauseYouWatched), isFalse);
      expect(extras.rows.map((r) => r.kind).toList(), [
        HomeExtraKind.genreA,
        HomeExtraKind.collections,
        HomeExtraKind.topRated,
        HomeExtraKind.genreB,
        HomeExtraKind.discovery,
      ]);

      // Calling ensureLoaded again must not retry the failed kind.
      await extras.ensureLoaded(6);
      expect(relatedAttempts, 1);
    });

    test('TTL reload keeps old row visible until new row lands', () async {
      var now = DateTime(2026, 3, 10, 9, 0);
      var version = 1;
      Completer<void>? reloadGate;

      final port = _populatedPort();
      port.onRelated = (seed, count) async {
        if (reloadGate != null) {
          await reloadGate.future;
        }
        return [for (var i = 1; i <= 7; i++) _movie('rel-v$version-$i')];
      };

      final extras = HomeExtras(port: port, words: _words, seed: 'p1', clock: () => now, ttl: const Duration(hours: 6));

      await extras.ensureLoaded(1);
      expect(extras.rows.single.row.items.first.id, 'rel-v1-1');

      // Before TTL expires, ensureLoaded does not reload.
      now = now.add(const Duration(hours: 5));
      version = 2;
      await extras.ensureLoaded(1);
      expect(extras.rows.single.row.items.first.id, 'rel-v1-1');

      // After TTL expires, reload runs in background while old row remains visible.
      now = now.add(const Duration(hours: 2));
      reloadGate = Completer<void>();
      final reloadFuture = extras.ensureLoaded(1);
      await Future<void>.delayed(Duration.zero);

      expect(extras.isLoading(HomeExtraKind.becauseYouWatched), isTrue);
      expect(extras.rows.single.row.items.first.id, 'rel-v1-1');

      reloadGate.complete();
      await reloadFuture;
      expect(extras.isLoading(HomeExtraKind.becauseYouWatched), isFalse);
      expect(extras.rows.single.row.items.first.id, 'rel-v2-1');
    });

    test('reset drops cached rows, failed states, and taste, and history is fetched once per library', () async {
      final port = _populatedPort();
      var failRelated = true;
      port.onRelated = (seed, count) async {
        if (failRelated) throw Exception('temporary');
        return [for (var i = 1; i <= 7; i++) _movie('rel-$i')];
      };

      final extras = HomeExtras(port: port, words: _words, seed: 'p1', clock: () => DateTime(2026, 3, 10));
      await extras.ensureLoaded(6);

      // History was fetched once for movies and once for shows even though byw, genreA, and genreB all used it.
      final historyCallsBefore = port.calls.where((c) => c.method == 'items' && _isHistoryQuery(c.query!)).toList();
      expect(historyCallsBefore.map((c) => c.target).toList(), [_moviesLib.id, _showsLib.id]);
      expect(extras.requestCount, port.calls.length);
      expect(extras.rows.any((r) => r.kind == HomeExtraKind.becauseYouWatched), isFalse);

      extras.reset();
      expect(extras.rows, isEmpty);
      expect(extras.requestCount, 0);

      failRelated = false;
      final callsBeforeSecondRun = port.calls.length;
      await extras.ensureLoaded(6);

      expect(extras.rows.any((r) => r.kind == HomeExtraKind.becauseYouWatched), isTrue);
      expect(extras.requestCount, port.calls.length - callsBeforeSecondRun);
      final historyCallsTotal = port.calls.where((c) => c.method == 'items' && _isHistoryQuery(c.query!)).toList();
      expect(historyCallsTotal, hasLength(4));
    });

    test('seasonal falls back from collections to matching genre to keyword search', () async {
      final port = _FakeHomeDataPort(movieLibraries: const [_moviesLib], showLibraries: const []);
      port.onCollections = (lib, size) async => [_collection('col-xmas', title: 'Christmas Hits', childCount: 2)];
      port.onCollectionItems = (col, size) async => [_movie('s-col-1'), _movie('s-col-2')];
      port.onGenres = (lib) async => const [LibraryGenre(title: 'Holiday', filterValue: 'g-holiday')];
      port.onItems = (lib, query) async {
        if (_genreFilterValue(query) == 'g-holiday') {
          return [_movie('s-gen-1'), _movie('s-gen-2')];
        }
        if (query.search == 'christmas') {
          return [_movie('s-search-1'), _movie('s-search-2'), _movie('s-col-1')];
        }
        return const [];
      };

      final extras = HomeExtras(port: port, words: _words, seed: 'p1', clock: () => DateTime(2026, 12, 10));
      await extras.ensureLoaded(2);

      final seasonal = extras.rows.singleWhere((r) => r.kind == HomeExtraKind.seasonal);
      expect(seasonal.order, 40);
      expect(seasonal.row.id, 'seasonal:christmas');
      expect(seasonal.row.title, 'Seasonal: christmas');
      expect(seasonal.row.kind, HomeRowKind.seasonal);
      expect(seasonal.row.shape, HomeCardShape.poster);
      expect(seasonal.row.items.map((i) => i.id).toList(), [
        's-col-1',
        's-col-2',
        's-gen-1',
        's-gen-2',
        's-search-1',
        's-search-2',
      ]);
    });
  });
}
