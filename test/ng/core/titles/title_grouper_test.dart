import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/core/titles/library_roles.dart';
import 'package:plezy/ng/core/titles/title_grouper.dart';

import '../../../test_helpers/media_items.dart';

void main() {
  group('groupTitles', () {
    test('joins matching items across libraries by imdb and transitively across keys', () {
      final std = testMediaItem(
        id: 'm-std',
        serverId: 'srv-1',
        libraryId: '1',
        title: 'Inception',
        raw: const {
          'Guid': [
            {'id': 'imdb://tt1375666'},
          ],
        },
      );
      final uhd = testMediaItem(
        id: 'm-4k',
        serverId: 'srv-1',
        libraryId: '2',
        title: 'Inception',
        raw: const {
          'Guid': [
            {'id': 'imdb://tt1375666'},
            {'id': 'tmdb://27205'},
          ],
        },
      );
      final stereo = testMediaItem(
        id: 'm-3d',
        serverId: 'srv-1',
        libraryId: '3',
        title: 'Inception',
        raw: const {
          'Guid': [
            {'id': 'tmdb://27205'},
          ],
        },
      );

      final groups = groupTitles(
        [std, uhd, stereo],
        roles: const {
          'srv-1:1': NgLibraryRole.standard,
          'srv-1:2': NgLibraryRole.uhd,
          'srv-1:3': NgLibraryRole.stereo3d,
        },
      );

      expect(groups, hasLength(1));
      expect(groups.single.items, [std, uhd, stereo]);
      expect(groups.single.copies.map((c) => c.role).toList(), [
        NgLibraryRole.standard,
        NgLibraryRole.uhd,
        NgLibraryRole.stereo3d,
      ]);
    });

    test('does not join items of different kinds', () {
      final movie = testMediaItem(
        id: 'm-1',
        kind: MediaKind.movie,
        serverId: 'srv-1',
        libraryId: '1',
        guid: 'plex://item/shared-guid',
      );
      final show = testMediaItem(
        id: 's-1',
        kind: MediaKind.show,
        serverId: 'srv-1',
        libraryId: '2',
        guid: 'plex://item/shared-guid',
      );

      final groups = groupTitles([movie, show]);
      expect(groups, hasLength(2));
      expect(groups[0].items, [movie]);
      expect(groups[1].items, [show]);
    });

    test('merges duplicate items of the same library into one title', () {
      final stdA = testMediaItem(
        id: 'std-a',
        serverId: 'srv-1',
        libraryId: '1',
        raw: const {
          'Guid': [
            {'id': 'imdb://tt0111161'},
          ],
        },
      );
      final stdB = testMediaItem(
        id: 'std-b',
        serverId: 'srv-1',
        libraryId: '1',
        raw: const {
          'Guid': [
            {'id': 'imdb://tt0111161'},
          ],
        },
      );
      final uhdA = testMediaItem(
        id: 'uhd-a',
        serverId: 'srv-1',
        libraryId: '2',
        raw: const {
          'Guid': [
            {'id': 'imdb://tt0111161'},
          ],
        },
      );
      final uhdB = testMediaItem(
        id: 'uhd-b',
        serverId: 'srv-1',
        libraryId: '2',
        raw: const {
          'Guid': [
            {'id': 'imdb://tt0111161'},
          ],
        },
      );

      final groups = groupTitles(
        [stdA, stdB, uhdA, uhdB],
        roles: const {'srv-1:1': NgLibraryRole.standard, 'srv-1:2': NgLibraryRole.uhd},
      );

      expect(groups, hasLength(1));
      expect(groups[0].items, [stdA, stdB, uhdA, uhdB]);
    });

    test('merges plain, 3D-edition and 4K copies of one film into one card', () {
      MediaItem copy(String id, String lib, {String? edition}) => MediaItem.plex(
        id: id,
        kind: MediaKind.movie,
        serverId: 'srv-1',
        libraryId: lib,
        title: 'Avatar',
        editionTitle: edition,
        raw: const {
          'Guid': [
            {'id': 'imdb://tt0499549'},
          ],
        },
      );
      final groups = groupTitles([copy('a', '1'), copy('b', '1', edition: '3D'), copy('c', '2')]);
      expect(groups, hasLength(1));
      expect(groups[0].items, hasLength(3));
    });

    test('keeps two different films with the same title apart', () {
      MediaItem film(String id, String imdb) => MediaItem.plex(
        id: id,
        kind: MediaKind.movie,
        serverId: 'srv-1',
        libraryId: '1',
        title: '1776',
        raw: {
          'Guid': [
            {'id': 'imdb://$imdb'},
          ],
        },
      );
      expect(groupTitles([film('a', 'tt0068156'), film('b', 'tt0123456')]), hasLength(2));
    });

    test('keeps keyless items single and orders groups by first item appearance', () {
      final keyless1 = testMediaItem(id: 'k-1', serverId: 'srv-1', libraryId: '1', title: 'Home Video 1');
      final movieB = testMediaItem(
        id: 'b-std',
        serverId: 'srv-1',
        libraryId: '1',
        raw: const {
          'Guid': [
            {'id': 'imdb://tt0000002'},
          ],
        },
      );
      final keyless2 = testMediaItem(id: 'k-2', serverId: 'srv-1', libraryId: '2', title: 'Home Video 2');
      final movieB4k = testMediaItem(
        id: 'b-4k',
        serverId: 'srv-1',
        libraryId: '2',
        raw: const {
          'Guid': [
            {'id': 'imdb://tt0000002'},
          ],
        },
      );

      final groups = groupTitles([keyless1, movieB, keyless2, movieB4k]);
      expect(groups, hasLength(3));
      expect(groups[0].items, [keyless1]);
      expect(groups[1].items, [movieB, movieB4k]);
      expect(groups[2].items, [keyless2]);
    });
  });
}
