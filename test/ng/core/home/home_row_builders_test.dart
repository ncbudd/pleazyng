import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/core/home/home_row.dart';
import 'package:plezy/ng/core/home/home_row_builders.dart';
import 'package:plezy/ng/core/home/home_title_key.dart';

import '../../../test_helpers/media_items.dart';

void main() {
  group('buildKeepWatching', () {
    test('places active-progress items first stably and dedups per title', () {
      final items = [
        testMediaItem(id: 'next-1', kind: MediaKind.episode, grandparentId: 'show-1', serverId: 's1'),
        testMediaItem(
          id: 'prog-1',
          kind: MediaKind.episode,
          grandparentId: 'show-1',
          serverId: 's1',
          durationMs: 1000,
          viewOffsetMs: 400,
        ),
        testMediaItem(id: 'next-2', kind: MediaKind.episode, grandparentId: 'show-2', serverId: 's1'),
        testMediaItem(
          id: 'prog-2',
          kind: MediaKind.movie,
          serverId: 's1',
          durationMs: 2000,
          viewOffsetMs: 500,
        ),
      ];

      final result = buildKeepWatching(items);
      expect(result.map((i) => i.id).toList(), ['prog-1', 'prog-2', 'next-2']);
      expect(buildKeepWatching(items, max: 2).map((i) => i.id).toList(), ['prog-1', 'prog-2']);
    });
  });

  group('isRecentlyAddedHub', () {
    test('recognises Plex, Jellyfin, and title-based recently added hubs', () {
      expect(
        isRecentlyAddedHub(
          const MediaHub(id: 'h1', identifier: 'movie.recentlyadded', title: 'Movies', type: 'movie', items: []),
        ),
        isTrue,
      );
      expect(
        isRecentlyAddedHub(
          const MediaHub(id: 'h2', identifier: 'library.5.recent', title: 'TV', type: 'show', items: []),
        ),
        isTrue,
      );
      expect(
        isRecentlyAddedHub(const MediaHub(id: 'h3', title: 'Recently Added in Movies', type: 'movie', items: [])),
        isTrue,
      );
      expect(
        isRecentlyAddedHub(
          const MediaHub(id: 'h4', identifier: 'movie.top', title: 'Top in Movies', type: 'movie', items: []),
        ),
        isFalse,
      );
    });
  });

  group('buildJustAddedMovies', () {
    test('merges copies from two library hubs, sorts by addedAt, and skips shows/episodes', () {
      final hub1 = MediaHub(
        id: 'h1',
        identifier: 'movie.recentlyadded.1',
        title: 'Recently Added Movies',
        type: 'movie',
        items: [
          testMediaItem(id: 'm-dup', guid: 'plex://movie/shared', addedAt: 100),
          testMediaItem(id: 'show-1', kind: MediaKind.show, addedAt: 999),
          testMediaItem(id: 'm-null', addedAt: null),
          testMediaItem(id: 'm-tie-1', addedAt: 200),
        ],
      );
      final hub2 = MediaHub(
        id: 'h2',
        identifier: 'library.2.recent',
        title: 'Latest Movies',
        type: 'movie',
        items: [
          testMediaItem(id: 'm-dup-2', guid: 'plex://movie/shared', addedAt: 500),
          testMediaItem(id: 'ep-1', kind: MediaKind.episode, grandparentId: 'show-1', addedAt: 900),
          testMediaItem(id: 'm-tie-2', addedAt: 200),
          testMediaItem(id: 'm-newest', addedAt: 300),
        ],
      );
      final cwHub = MediaHub(
        id: 'cw',
        identifier: 'home.continue',
        title: 'Recently Added',
        type: 'movie',
        items: [testMediaItem(id: 'm-cw', addedAt: 1000)],
      );

      final result = buildJustAddedMovies([hub1, hub2, cwHub]);
      expect(result.map((i) => i.id).toList(), ['m-newest', 'm-tie-1', 'm-tie-2', 'm-dup', 'm-null']);
    });
  });

  group('watchedShowKeys and buildNewEpisodes', () {
    test('returns personal episodes when 6+ match and falls back otherwise', () {
      final onDeck = [
        for (var i = 1; i <= 5; i++)
          testMediaItem(id: 'od-$i', kind: MediaKind.episode, grandparentId: 'show-$i', serverId: 's1'),
      ];
      final showHub = MediaHub(
        id: 'shows',
        identifier: 'tv.top',
        title: 'Top Shows',
        type: 'show',
        items: [
          testMediaItem(id: 'show-6', kind: MediaKind.show, serverId: 's1', viewedLeafCount: 3),
          testMediaItem(id: 'show-unwatched', kind: MediaKind.show, serverId: 's1', viewedLeafCount: 0),
        ],
      );

      final watched = watchedShowKeys(onDeck, [showHub]);
      expect(watched, hasLength(6));

      final recentTv = MediaHub(
        id: 'tv-recent',
        identifier: 'tv.recentlyadded',
        title: 'Recently Added TV',
        type: 'episode',
        items: [
          for (var i = 1; i <= 6; i++)
            testMediaItem(
              id: 'ep-$i',
              kind: MediaKind.episode,
              grandparentId: 'show-$i',
              serverId: 's1',
              addedAt: i * 10,
            ),
          testMediaItem(
            id: 'ep-other',
            kind: MediaKind.episode,
            grandparentId: 'show-99',
            serverId: 's1',
            addedAt: 999,
          ),
        ],
      );

      final personalResult = buildNewEpisodes([recentTv], watchedShowKeys: watched);
      expect(personalResult.personal, isTrue);
      expect(personalResult.items.map((i) => i.id).toList(), ['ep-6', 'ep-5', 'ep-4', 'ep-3', 'ep-2', 'ep-1']);

      final fewWatched = {homeTitleKey(onDeck.first)};
      final fallbackResult = buildNewEpisodes([recentTv], watchedShowKeys: fewWatched);
      expect(fallbackResult.personal, isFalse);
      expect(fallbackResult.items.first.id, 'ep-other');
      expect(fallbackResult.items, hasLength(7));
    });
  });

  group('passThroughHubs, isBrowsableVideoHub, and shapeForHub', () {
    test('drops continue watching, next up, recently added, empty, and music/photo hubs', () {
      final cw = MediaHub(
        id: 'cw',
        identifier: 'home.continue',
        title: 'Continue Watching',
        type: 'mixed',
        items: [testMediaItem(id: 'm1')],
      );
      final nextUp = MediaHub(
        id: 'nu',
        identifier: 'home.nextup',
        title: 'Next Up',
        type: 'episode',
        items: [testMediaItem(id: 'e1', kind: MediaKind.episode)],
      );
      final recent = MediaHub(
        id: 'rec',
        identifier: 'movie.recentlyadded',
        title: 'Recently Added',
        type: 'movie',
        items: [testMediaItem(id: 'm2')],
      );
      final music = MediaHub(
        id: 'mus',
        identifier: 'music.recent',
        title: 'Top Albums',
        type: 'album',
        items: [
          testMediaItem(id: 'a1', kind: MediaKind.album),
          testMediaItem(id: 't1', kind: MediaKind.track),
          testMediaItem(id: 'm3', kind: MediaKind.movie),
        ],
      );
      final photo = MediaHub(
        id: 'pho',
        identifier: 'photo.hub',
        title: 'Photos',
        type: 'photo',
        items: [testMediaItem(id: 'p1', kind: MediaKind.photo)],
      );
      const empty = MediaHub(id: 'emp', identifier: 'movie.top', title: 'Empty', type: 'movie', items: []);
      final validMovies = MediaHub(
        id: 'top-m',
        identifier: 'movie.top',
        title: 'Top in Movies',
        type: 'movie',
        items: [testMediaItem(id: 'm4')],
      );
      final validEpisodes = MediaHub(
        id: 'top-e',
        identifier: 'tv.trending',
        title: 'Trending Episodes',
        type: 'episode',
        items: [
          testMediaItem(id: 'e2', kind: MediaKind.episode),
          testMediaItem(id: 'c1', kind: MediaKind.clip),
          testMediaItem(id: 'm5', kind: MediaKind.movie),
        ],
      );

      expect(isBrowsableVideoHub(music), isFalse);
      expect(isBrowsableVideoHub(photo), isFalse);
      expect(isBrowsableVideoHub(empty), isFalse);
      expect(isBrowsableVideoHub(validMovies), isTrue);

      final passed = passThroughHubs([cw, nextUp, recent, music, photo, empty, validMovies, validEpisodes]);
      expect(passed.map((h) => h.id).toList(), ['top-m', 'top-e']);

      expect(shapeForHub(validMovies), HomeCardShape.poster);
      expect(shapeForHub(validEpisodes), HomeCardShape.landscape);
    });
  });
}
