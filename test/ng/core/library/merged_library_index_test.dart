import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/library_query.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/media/media_version.dart';
import 'package:plezy/ng/core/library/merged_library_index.dart';
import 'package:plezy/ng/core/titles/library_roles.dart';

import '../../../test_helpers/media_items.dart';

void main() {
  final moviesLib = const MediaLibrary(
    id: '1',
    backend: MediaBackend.plex,
    title: 'Movies',
    kind: MediaKind.movie,
    serverId: 'srv-1',
  );
  final movies4kLib = const MediaLibrary(
    id: '2',
    backend: MediaBackend.plex,
    title: 'Movies4k',
    kind: MediaKind.movie,
    serverId: 'srv-1',
  );
  final movies3dLib = const MediaLibrary(
    id: '3',
    backend: MediaBackend.plex,
    title: 'Movies3D',
    kind: MediaKind.movie,
    serverId: 'srv-1',
  );
  final moviesGroup = buildLibraryGroups([moviesLib, movies4kLib, movies3dLib]).single;

  group('comparatorForSort', () {
    test('sorts by titleSort ignoring leading articles and breaks ties by title', () {
      final index = MergedLibraryIndex(group: moviesGroup);
      final matrix = testMediaItem(id: 'm1', serverId: 'srv-1', libraryId: '1', title: 'The Matrix');
      final alien = testMediaItem(id: 'm2', serverId: 'srv-1', libraryId: '1', title: 'Alien');
      final arrival = testMediaItem(id: 'm3', serverId: 'srv-1', libraryId: '1', title: 'An Arrival');

      index.setPrimary([matrix, alien, arrival], complete: true);
      final sorted = [...index.titles]..sort(comparatorForSort(null));
      expect(sorted.map((g) => g.display.id).toList(), ['m2', 'm3', 'm1']);
    });

    test('supports year, addedAt, rating, and lastViewedAt', () {
      final index = MergedLibraryIndex(group: moviesGroup);
      final older = testMediaItem(
        id: 'old',
        serverId: 'srv-1',
        libraryId: '1',
        title: 'Old',
        year: 1980,
        addedAt: 100,
        rating: 7.5,
        lastViewedAt: 500,
      );
      final newer = testMediaItem(
        id: 'new',
        serverId: 'srv-1',
        libraryId: '1',
        title: 'New',
        year: 2022,
        addedAt: 300,
        rating: 9.0,
        lastViewedAt: 200,
      );

      index.setPrimary([older, newer], complete: true);
      final list = index.titles;

      final byYearAsc = [...list]
        ..sort(comparatorForSort(const LibrarySort(field: 'year', direction: LibrarySortDirection.ascending)));
      expect(byYearAsc.map((g) => g.display.id).toList(), ['old', 'new']);

      final byRatingDesc = [...list]..sort(comparatorForSort(const LibrarySort(field: 'rating')));
      expect(byRatingDesc.map((g) => g.display.id).toList(), ['new', 'old']);

      final byAddedDesc = [...list]..sort(comparatorForSort(const LibrarySort(field: 'addedAt')));
      expect(byAddedDesc.map((g) => g.display.id).toList(), ['new', 'old']);

      final byLastViewedDesc = [...list]..sort(comparatorForSort(const LibrarySort(field: 'lastViewedAt')));
      expect(byLastViewedDesc.map((g) => g.display.id).toList(), ['old', 'new']);
    });
  });

  group('MergedLibraryIndex', () {
    test('attaches copies progressively, holds secondary-only until complete, and tracks lookup/completion', () {
      final alienStd = testMediaItem(
        id: 'alien-std',
        serverId: 'srv-1',
        libraryId: '1',
        title: 'Alien',
        raw: const {
          'Guid': [
            {'id': 'imdb://tt0078748'},
          ],
        },
        mediaVersions: const [MediaVersion(id: 'v1', width: 1920, height: 1080)],
      );
      final duneStd = testMediaItem(
        id: 'dune-std',
        serverId: 'srv-1',
        libraryId: '1',
        title: 'Dune',
        raw: const {
          'Guid': [
            {'id': 'imdb://tt1160419'},
          ],
        },
      );
      final blade4kOnly = testMediaItem(
        id: 'blade-4k',
        serverId: 'srv-1',
        libraryId: '2',
        title: 'The Blade Runner',
        raw: const {
          'Guid': [
            {'id': 'imdb://tt0083658'},
          ],
        },
        mediaVersions: const [MediaVersion(id: 'v2', width: 3840, height: 2160)],
      );
      final dune4k = testMediaItem(
        id: 'dune-4k',
        serverId: 'srv-1',
        libraryId: '2',
        title: 'Dune',
        raw: const {
          'Guid': [
            {'id': 'imdb://tt1160419'},
          ],
        },
        mediaVersions: const [MediaVersion(id: 'v3', width: 3840, height: 2160)],
      );

      final index = MergedLibraryIndex(group: moviesGroup);

      // Page 1 of primary (incomplete) + full 4K secondary.
      index.setPrimary([alienStd], complete: false);
      index.setMember(movies4kLib.globalKey, [blade4kOnly, dune4k]);

      expect(index.count, 1);
      expect(index.secondaryOnlyCount, 2);
      expect(index.isComplete, isFalse);
      expect(index.titles.map((t) => t.display.id).toList(), ['alien-std']);
      expect(index.titleForItem(blade4kOnly), isNull);
      expect(index.indexOfItem(blade4kOnly), -1);

      // Page 2 completes primary, attaching dune4k to duneStd and inserting blade4kOnly by sort order.
      index.setPrimary([alienStd, duneStd], complete: true);
      expect(index.isComplete, isFalse); // Movies3D not set yet.
      expect(index.count, 3);
      expect(index.secondaryOnlyCount, 1);
      expect(index.titles.map((t) => t.display.id).toList(), ['alien-std', 'blade-4k', 'dune-std']);

      expect(index.indexOfItem(dune4k), 2);
      final duneGroup = index.titleForItem(dune4k);
      expect(duneGroup, isNotNull);
      expect(duneGroup!.items, [dune4k, duneStd]);

      // Setting the remaining secondary member completes the index.
      index.setMember(movies3dLib.globalKey, const []);
      expect(index.isComplete, isTrue);
    });
  });
}
