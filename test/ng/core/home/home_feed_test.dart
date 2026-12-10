import 'package:fake_async/fake_async.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/core/home/home_cache.dart';
import 'package:plezy/ng/core/home/home_feed.dart';
import 'package:plezy/ng/core/home/home_row.dart';

import '../../../test_helpers/media_items.dart';

const HomeRowTitles _titles = HomeRowTitles(
  keepWatching: 'Keep Watching',
  justAddedMovies: 'Just Added Movies',
  newEpisodes: 'New Episodes',
  justAddedShows: 'Just Added Shows',
);

class _FakeHomeShelfSource extends ChangeNotifier implements HomeShelfSource {
  @override
  List<MediaItem> onDeck = const [];

  @override
  List<MediaHub> hubs = const [];

  @override
  bool isOnDeckLoading = false;

  @override
  bool areHubsLoading = false;

  int loads = 0;

  @override
  Future<void> load() {
    loads++;
    return Future<void>.value();
  }

  void emit() => notifyListeners();

  @override
  bool get hasListeners => super.hasListeners;
}

List<MediaItem> _movies(String prefix, int count) => [
  for (var i = 1; i <= count; i++) testMediaItem(id: '$prefix-$i', kind: MediaKind.movie, serverId: 's1', addedAt: i),
];

void main() {
  group('HomeFeed', () {
    test(
      'empty cache while loading keeps model empty and isWaiting true, then goes live and caches snapshot',
      () async {
        final source = _FakeHomeShelfSource()
          ..isOnDeckLoading = true
          ..areHubsLoading = true;
        final cache = MemoryHomeCacheStore();
        final feed = HomeFeed(
          source: source,
          cache: cache,
          profileKey: 'profile-a',
          titles: _titles,
          clock: () => DateTime(2026, 12, 10, 10, 0),
        );
        addTearDown(feed.dispose);

        await feed.start();

        expect(feed.model.isEmpty, isTrue);
        expect(feed.isWaiting, isTrue);
        expect(feed.isLive, isFalse);
        expect(feed.isFromCache, isFalse);

        source
          ..onDeck = [
            testMediaItem(
              id: 'ep-1',
              kind: MediaKind.episode,
              grandparentId: 'show-1',
              serverId: 's1',
              durationMs: 1000,
              viewOffsetMs: 400,
            ),
          ]
          ..hubs = [
            MediaHub(
              id: 'recent-movies',
              identifier: 'movie.recentlyadded',
              title: 'Recently Added',
              type: 'movie',
              serverId: 's1',
              items: _movies('jam', 7),
            ),
          ]
          ..isOnDeckLoading = false
          ..areHubsLoading = false
          ..emit();

        await Future<void>.delayed(Duration.zero);

        expect(feed.model.rows, hasLength(2));
        expect(feed.isLive, isTrue);
        expect(feed.isFromCache, isFalse);
        expect(feed.isWaiting, isFalse);

        final decoded = HomeSnapshot.tryDecode(await cache.read('profile-a'));
        expect(decoded, isNotNull);
        expect(decoded!.rows, feed.model.rows);
      },
    );

    test('shows cached rows while loading, swaps in each shelf as it lands, and goes live when both are in', () async {
      final cache = MemoryHomeCacheStore();
      final initialSource = _FakeHomeShelfSource()
        ..onDeck = [
          testMediaItem(id: 'cached-ep', kind: MediaKind.episode, grandparentId: 'cached-show', serverId: 's1'),
        ]
        ..hubs = [
          MediaHub(
            id: 'cached-movies',
            identifier: 'movie.recentlyadded',
            title: 'Recently Added',
            type: 'movie',
            serverId: 's1',
            items: _movies('cached', 7),
          ),
        ];

      final firstFeed = HomeFeed(
        source: initialSource,
        cache: cache,
        profileKey: 'profile-b',
        titles: _titles,
        clock: () => DateTime(2026, 12, 10, 10, 0),
      );
      await firstFeed.start();
      await Future<void>.delayed(Duration.zero);
      final cachedRowIds = firstFeed.model.rows.map((row) => row.id).toList();
      final cachedFirstItemId = firstFeed.model.rows.first.items.first.id;
      firstFeed.dispose();

      final secondSource = _FakeHomeShelfSource()
        ..isOnDeckLoading = true
        ..areHubsLoading = true;
      final secondFeed = HomeFeed(
        source: secondSource,
        cache: cache,
        profileKey: 'profile-b',
        titles: _titles,
        clock: () => DateTime(2026, 12, 10, 11, 0),
      );
      addTearDown(secondFeed.dispose);

      await secondFeed.start();

      expect(secondFeed.isFromCache, isTrue);
      expect(secondFeed.isLive, isFalse);
      expect(secondFeed.model.rows.map((row) => row.id).toList(), cachedRowIds);
      expect(secondFeed.model.rows.first.items.first.id, cachedFirstItemId);

      // The hubs land while Keep watching is still out: hub rows go live, the cached Keep watching row stays.
      secondSource
        ..areHubsLoading = false
        ..hubs = [
          MediaHub(
            id: 'partial-top',
            identifier: 'movie.topwatched',
            title: 'Top in Movies',
            type: 'movie',
            serverId: 's1',
            items: _movies('partial', 7),
          ),
        ]
        ..emit();

      expect(secondFeed.isFromCache, isFalse);
      expect(secondFeed.isLive, isFalse);
      expect(secondFeed.model.rows.map((row) => row.id).toList(), ['keep-watching', 'hub:s1:movie.topwatched']);
      expect(secondFeed.model.rows.first.items.first.id, cachedFirstItemId);

      // Keep watching lands; the feed is live.
      secondSource
        ..onDeck = [testMediaItem(id: 'live-ep', kind: MediaKind.episode, grandparentId: 'live-show', serverId: 's1')]
        ..isOnDeckLoading = false
        ..emit();

      await Future<void>.delayed(Duration.zero);

      expect(secondFeed.isLive, isTrue);
      expect(secondFeed.isFromCache, isFalse);
      expect(secondFeed.model.rows.first.items.first.id, 'live-ep');
      expect(secondFeed.model.rows.map((row) => row.id).toList(), ['keep-watching', 'hub:s1:movie.topwatched']);
    });

    test('does not notify listeners again when emitting with the same list instances', () async {
      final onDeck = [testMediaItem(id: 'ep-1', kind: MediaKind.episode, grandparentId: 's1', serverId: 'srv')];
      final hubs = [
        MediaHub(
          id: 'recent',
          identifier: 'movie.recentlyadded',
          title: 'Recently Added',
          type: 'movie',
          serverId: 'srv',
          items: _movies('m', 7),
        ),
      ];
      final source = _FakeHomeShelfSource()
        ..onDeck = onDeck
        ..hubs = hubs;
      final feed = HomeFeed(
        source: source,
        cache: MemoryHomeCacheStore(),
        profileKey: 'profile-c',
        titles: _titles,
        clock: () => DateTime(2026, 12, 10, 12, 0),
      );
      addTearDown(feed.dispose);

      await feed.start();
      await Future<void>.delayed(Duration.zero);
      expect(feed.isLive, isTrue);

      var notifications = 0;
      feed.addListener(() => notifications++);

      source.emit();
      source.emit();

      expect(notifications, 0);
    });

    test('a shelf still out at the deadline is asked for once more, then Home goes on without it', () {
      fakeAsync((async) {
        final source = _FakeHomeShelfSource()
          ..areHubsLoading = true
          ..onDeck = [testMediaItem(id: 'ep-1', kind: MediaKind.episode, grandparentId: 'show-1', serverId: 's1')];
        final feed = HomeFeed(
          source: source,
          cache: MemoryHomeCacheStore(),
          profileKey: 'profile-t',
          titles: _titles,
          clock: () => DateTime(2026, 12, 10, 12, 0),
        );
        feed.start();
        async.flushMicrotasks();
        expect(feed.onDeckState, HomePartState.loaded);
        expect(feed.hubsState, HomePartState.waiting);
        expect(feed.model.rows.map((row) => row.id), ['keep-watching'], reason: 'no waiting for both shelves');

        async.elapse(const Duration(seconds: 7));
        expect(source.loads, 0);
        async.elapse(const Duration(seconds: 1));
        expect(source.loads, 1);
        async.elapse(const Duration(seconds: 8));
        expect(source.loads, 1);
        expect(feed.hubsState, HomePartState.timedOut);
        expect(feed.isLive, isFalse);
        expect(feed.model.rows.map((row) => row.id), ['keep-watching']);
        expect(async.pendingTimers, isEmpty);
        feed.dispose();
      });
    });

    test('a profile re-bind that settles while a shelf is out retries it once', () {
      fakeAsync((async) {
        final source = _FakeHomeShelfSource()..areHubsLoading = true;
        final binding = ValueNotifier(true);
        final feed = HomeFeed(
          source: source,
          cache: MemoryHomeCacheStore(),
          profileKey: 'profile-r',
          titles: _titles,
          clock: () => DateTime(2026, 12, 10, 12, 0),
          binding: binding,
        );
        feed.start();
        async.flushMicrotasks();
        binding.value = false;
        expect(source.loads, 1);
        binding
          ..value = true
          ..value = false;
        expect(source.loads, 1, reason: 'only once');

        source
          ..hubs = [
            MediaHub(
              id: 'top',
              identifier: 'movie.topwatched',
              title: 'Top in Movies',
              type: 'movie',
              serverId: 's1',
              items: _movies('top', 7),
            ),
          ]
          ..areHubsLoading = false
          ..emit();
        expect(feed.isLive, isTrue);
        expect(async.pendingTimers, isEmpty, reason: 'deadline and fallback timers stop once both shelves are in');
        feed.dispose();
        binding.dispose();
      });
    });

    test('a re-bind with both shelves in does not reload', () async {
      final source = _FakeHomeShelfSource();
      final binding = ValueNotifier(true);
      final feed = HomeFeed(
        source: source,
        cache: MemoryHomeCacheStore(),
        profileKey: 'profile-s',
        titles: _titles,
        clock: () => DateTime(2026, 12, 10, 12, 0),
        binding: binding,
      );
      addTearDown(feed.dispose);
      addTearDown(binding.dispose);
      await feed.start();
      binding.value = false;
      expect(source.loads, 0);
    });

    test('dispose removes the listener from the source', () async {
      final source = _FakeHomeShelfSource();
      final feed = HomeFeed(
        source: source,
        cache: MemoryHomeCacheStore(),
        profileKey: 'profile-d',
        titles: _titles,
        clock: () => DateTime(2026, 12, 10, 12, 0),
      );

      expect(source.hasListeners, isFalse);

      await feed.start();
      expect(source.hasListeners, isTrue);

      feed.dispose();
      expect(source.hasListeners, isFalse);
    });
  });
}
