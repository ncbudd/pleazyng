import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_hub.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/core/home/home_engine.dart';
import 'package:plezy/ng/core/home/home_row.dart';
import 'package:plezy/ng/core/home/home_title_key.dart';

import '../../../test_helpers/media_items.dart';

const HomeRowTitles _titles = HomeRowTitles(
  keepWatching: 'KW',
  justAddedMovies: 'JAM',
  newEpisodes: 'NE',
  justAddedShows: 'JAS',
);

const String _eligibleSummary =
    'A sprawling sixty-plus character description that clearly qualifies this title for spotlight.';

class _FakeHomeRowSource implements HomeRowSource {
  const _FakeHomeRowSource(this.rows);

  final List<HomeRow> rows;

  @override
  List<HomeRow> build(HomeContext context) => rows;
}

MediaItem _movie(String id, {int? addedAt, double? rating, String? summary, String? artPath, String serverId = 's1'}) =>
    testMediaItem(
      id: id,
      kind: MediaKind.movie,
      serverId: serverId,
      addedAt: addedAt,
      rating: rating,
      summary: summary,
      artPath: artPath,
    );

MediaItem _episode(
  String id, {
  required String grandparentId,
  String serverId = 's1',
  int? addedAt,
  int? durationMs,
  int? viewOffsetMs,
}) => testMediaItem(
  id: id,
  kind: MediaKind.episode,
  grandparentId: grandparentId,
  serverId: serverId,
  addedAt: addedAt,
  durationMs: durationMs,
  viewOffsetMs: viewOffsetMs,
);

void main() {
  group('buildHome', () {
    test('keepWatching keeps one item per show with in-progress episodes first', () {
      final onDeck = [
        _episode('next-up-1', grandparentId: 'show-3', addedAt: 500),
        _episode('prog-1a', grandparentId: 'show-1', durationMs: 2000, viewOffsetMs: 500, addedAt: 400),
        _episode('prog-1b', grandparentId: 'show-1', durationMs: 2000, viewOffsetMs: 900, addedAt: 300),
        _episode('prog-2', grandparentId: 'show-2', durationMs: 2000, viewOffsetMs: 300, addedAt: 200),
      ];

      final model = buildHome(
        HomeInputs(onDeck: onDeck, hubs: const [], titles: _titles, day: DateTime(2026, 12, 10), seed: 'profile-1'),
      );

      expect(model.rows, hasLength(1));
      final kw = model.rows.single;
      expect(kw.kind, HomeRowKind.keepWatching);
      expect(kw.title, _titles.keepWatching);
      expect(kw.items.map((item) => item.id).toList(), ['prog-1a', 'prog-2', 'next-up-1']);
    });

    test('orders keepWatching, justAddedMovies, newEpisodes, serverHub and dedupes movies', () {
      // 3 in-progress episodes from 2 shows plus next-up episodes so watchedShowKeys covers the
      // 6+ distinct shows required for personal newEpisodes to survive row minItems (6).
      final onDeck = [
        _episode('next-up-3', grandparentId: 'show-3', addedAt: 900),
        _episode('prog-1a', grandparentId: 'show-1', durationMs: 1000, viewOffsetMs: 300, addedAt: 800),
        _episode('prog-1b', grandparentId: 'show-1', durationMs: 1000, viewOffsetMs: 600, addedAt: 700),
        _episode('prog-2', grandparentId: 'show-2', durationMs: 1000, viewOffsetMs: 400, addedAt: 600),
        for (var i = 4; i <= 8; i++) _episode('next-up-$i', grandparentId: 'show-$i', addedAt: 500 - i),
      ];

      final recentMovies = MediaHub(
        id: 'hub-recent-movies',
        identifier: 'movie.recentlyadded',
        title: 'Recently Added Movies',
        type: 'movie',
        serverId: 's1',
        items: [
          _movie('shared-movie', addedAt: 2000),
          for (var i = 1; i <= 9; i++) _movie('jam-$i', addedAt: 1000 + i),
        ],
      );

      final recentTv = MediaHub(
        id: 'hub-recent-tv',
        identifier: 'tv.recentlyadded',
        title: 'Recently Added TV',
        type: 'episode',
        serverId: 's1',
        items: [for (var i = 1; i <= 8; i++) _episode('recent-ep-$i', grandparentId: 'show-$i', addedAt: 3000 + i)],
      );

      final topMovies = MediaHub(
        id: 'hub-top-movies',
        identifier: 'movie.topwatched',
        title: 'Top in Movies',
        type: 'movie',
        serverId: 's1',
        items: [
          _movie('shared-movie', addedAt: 2000),
          for (var i = 1; i <= 7; i++) _movie('top-$i', addedAt: 500 + i),
        ],
      );

      final model = buildHome(
        HomeInputs(
          onDeck: onDeck,
          hubs: [recentMovies, recentTv, topMovies],
          titles: _titles,
          day: DateTime(2026, 12, 10),
          seed: 'profile-1',
        ),
      );

      expect(model.rows.map((row) => row.kind).toList(), [
        HomeRowKind.keepWatching,
        HomeRowKind.justAddedMovies,
        HomeRowKind.newEpisodes,
        HomeRowKind.serverHub,
      ]);

      final kw = model.rows[0];
      expect(kw.items.map((item) => item.id).toList(), [
        'prog-1a',
        'prog-2',
        'next-up-3',
        'next-up-4',
        'next-up-5',
        'next-up-6',
        'next-up-7',
        'next-up-8',
      ]);

      final jam = model.rows[1];
      expect(jam.title, _titles.justAddedMovies);
      expect(jam.items, hasLength(10));

      final newEpisodes = model.rows[2];
      expect(newEpisodes.title, _titles.newEpisodes);
      expect(newEpisodes.items, hasLength(8));

      final serverHub = model.rows[3];
      expect(serverHub.title, 'Top in Movies');
      expect(serverHub.items, hasLength(7));

      final sharedAppearancesOutsideKw = [
        for (final row in model.rows)
          if (row.kind != HomeRowKind.keepWatching)
            for (final item in row.items)
              if (item.id == 'shared-movie') item,
      ];
      expect(sharedAppearancesOutsideKw, hasLength(1));
    });

    test('uses justAddedShows kind and title when recent TV episodes are not from onDeck shows', () {
      final onDeck = [
        _episode('prog-1a', grandparentId: 'watched-1', durationMs: 1000, viewOffsetMs: 250),
        _episode('prog-1b', grandparentId: 'watched-1', durationMs: 1000, viewOffsetMs: 500),
        _episode('prog-2', grandparentId: 'watched-2', durationMs: 1000, viewOffsetMs: 300),
        _episode('next-up', grandparentId: 'watched-3'),
      ];

      final recentTv = MediaHub(
        id: 'hub-recent-tv',
        identifier: 'tv.recentlyadded',
        title: 'Recently Added TV',
        type: 'episode',
        serverId: 's1',
        items: [
          for (var i = 1; i <= 8; i++) _episode('other-ep-$i', grandparentId: 'other-show-$i', addedAt: 1000 + i),
        ],
      );

      final model = buildHome(
        HomeInputs(onDeck: onDeck, hubs: [recentTv], titles: _titles, day: DateTime(2026, 12, 10), seed: 'profile-1'),
      );

      expect(model.rows.map((row) => row.kind).toList(), [HomeRowKind.keepWatching, HomeRowKind.justAddedShows]);
      // Keep watching (3 shows) tops up to 7 with recently added episodes; they stay in the shows row too, since
      // taking them out would leave it under its 6.
      expect(model.rows[0].items, hasLength(7));
      expect(model.rows[1].title, _titles.justAddedShows);
      expect(model.rows[1].items, hasLength(8));
    });

    test('keepWatching with two cards and no new episodes tops up from the other hubs, never a short row', () {
      final onDeck = [
        _episode('prog-1', grandparentId: 'watched-1', durationMs: 1000, viewOffsetMs: 250),
        _episode('next-up', grandparentId: 'watched-2'),
      ];
      final other = MediaHub(
        id: 'hub-other',
        identifier: 'home.because',
        title: 'Because you watched X',
        type: 'show',
        serverId: 's1',
        items: [
          for (var i = 1; i <= 9; i++)
            testMediaItem(id: 'other-$i', kind: MediaKind.show, serverId: 's1', addedAt: 100 + i),
        ],
      );

      final model = buildHome(
        HomeInputs(onDeck: onDeck, hubs: [other], titles: _titles, day: DateTime(2026, 12, 10), seed: 'profile-1'),
      );

      expect(model.rows.first.kind, HomeRowKind.keepWatching);
      expect(model.rows.first.items, hasLength(HomeContext.keepWatchingMin));
      // Only the on-deck entries resume and offer "Remove from Continue Watching"; the borrowed cards act normally.
      final row = model.rows.first;
      expect(
        [
          for (final item in row.items)
            if (row.resumes(item)) item.id,
        ],
        ['prog-1', 'next-up'],
      );
    });

    test('Keep watching remembers its genuine entries through JSON (the Home snapshot)', () {
      final row = HomeRow(
        id: 'keep-watching',
        kind: HomeRowKind.keepWatching,
        title: 'Keep watching',
        shape: HomeCardShape.landscape,
        items: [
          _episode('prog-1', grandparentId: 'w1'),
          testMediaItem(id: 'other-1', kind: MediaKind.show, serverId: 's1'),
        ],
        resumeKeys: {_episode('prog-1', grandparentId: 'w1').globalKey},
      );
      final back = HomeRow.fromJson(row.toJson());
      expect([for (final item in back.items) back.resumes(item)], [true, false]);
      expect(back, row);
      // A row from before the marking (no keys) keeps treating every card as genuine.
      expect(row.copyWith().resumeKeys, row.resumeKeys);
    });

    test('picks at most 6 deterministic spotlight items excluded from non-keepWatching rows', () {
      final recentMovies = MediaHub(
        id: 'hub-recent-movies',
        identifier: 'movie.recentlyadded',
        title: 'Recently Added Movies',
        type: 'movie',
        serverId: 's1',
        items: [
          for (var i = 1; i <= 12; i++)
            _movie(
              'spot-recent-$i',
              addedAt: 2000 + i,
              rating: 7.0 + i * 0.1,
              summary: _eligibleSummary,
              artPath: '/art/spot-recent-$i.jpg',
            ),
        ],
      );

      final topMovies = MediaHub(
        id: 'hub-top-movies',
        identifier: 'movie.topwatched',
        title: 'Top in Movies',
        type: 'movie',
        serverId: 's1',
        items: [
          for (var i = 1; i <= 12; i++)
            _movie(
              'spot-top-$i',
              addedAt: 1000 + i,
              rating: 8.0 + i * 0.1,
              summary: _eligibleSummary,
              artPath: '/art/spot-top-$i.jpg',
            ),
        ],
      );

      final inputs = HomeInputs(
        onDeck: const [],
        hubs: [recentMovies, topMovies],
        titles: _titles,
        day: DateTime(2026, 12, 10),
        seed: 'profile-1',
      );

      final modelA = buildHome(inputs);
      final modelB = buildHome(inputs);

      expect(modelA.spotlight.length, inInclusiveRange(1, 6));
      expect(modelA.spotlight.map((item) => item.id).toList(), modelB.spotlight.map((item) => item.id).toList());

      final spotlightKeys = {for (final item in modelA.spotlight) homeTitleKey(item)};
      for (final row in modelA.rows) {
        if (row.kind == HomeRowKind.keepWatching) continue;
        for (final item in row.items) {
          expect(spotlightKeys.contains(homeTitleKey(item)), isFalse);
        }
      }
    });

    test('accepts custom sources list and respects maxRows', () {
      final customMovies = [for (var i = 1; i <= 7; i++) _movie('custom-$i', addedAt: i)];
      final customRow = HomeRow(
        id: 'r2-custom',
        kind: HomeRowKind.discovery,
        title: 'Because You Watched',
        shape: HomeCardShape.poster,
        items: customMovies,
      );

      final inputs = HomeInputs(
        onDeck: const [],
        hubs: const [],
        titles: _titles,
        day: DateTime(2026, 12, 10),
        seed: 'profile-1',
      );

      final customModel = buildHome(
        inputs,
        sources: [
          _FakeHomeRowSource([customRow]),
        ],
      );
      expect(customModel.rows, hasLength(1));
      expect(customModel.rows.single.id, 'r2-custom');
      expect(customModel.rows.single.kind, HomeRowKind.discovery);
      expect(customModel.rows.single.items, hasLength(7));

      final manySources = [
        for (var r = 1; r <= 4; r++)
          _FakeHomeRowSource([
            HomeRow(
              id: 'row-$r',
              kind: HomeRowKind.serverHub,
              title: 'Row $r',
              shape: HomeCardShape.poster,
              items: [for (var i = 1; i <= 6; i++) _movie('r$r-$i')],
            ),
          ]),
      ];

      final cappedModel = buildHome(inputs, sources: manySources, maxRows: 2);
      expect(cappedModel.rows.map((row) => row.id).toList(), ['row-1', 'row-2']);
    });
  });
}
