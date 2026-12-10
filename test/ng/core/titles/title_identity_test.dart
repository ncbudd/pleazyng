import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/core/titles/title_identity.dart';

import '../../../test_helpers/media_items.dart';

void main() {
  group('titleIdentityKeys', () {
    test('extracts imdb and tmdb keys for movies and shows', () {
      final movie = testMediaItem(
        id: 'm-1',
        kind: MediaKind.movie,
        raw: const {
          'Guid': [
            {'id': 'imdb://tt0499549'},
            {'id': 'tmdb://19995'},
          ],
        },
      );
      expect(titleIdentityKeys(movie), {'movie/imdb:tt0499549', 'movie/tmdb:19995'});

      final show = testMediaItem(
        id: 's-1',
        backend: MediaBackend.jellyfin,
        kind: MediaKind.show,
        raw: const {
          'ProviderIds': {'Imdb': 'tt0903747', 'Tvdb': '81189'},
        },
      );
      expect(titleIdentityKeys(show), {'show/imdb:tt0903747', 'show/tvdb:81189'});
    });

    test('includes plex guid when guid starts with plex://', () {
      final movie = testMediaItem(
        id: 'm-2',
        kind: MediaKind.movie,
        guid: 'plex://movie/5d776824880197001ec9038e',
        raw: const {
          'Guid': [
            {'id': 'imdb://tt0111161'},
          ],
        },
      );
      expect(titleIdentityKeys(movie), {'movie/imdb:tt0111161', 'plex:plex://movie/5d776824880197001ec9038e'});

      final localOnly = testMediaItem(id: 'm-3', kind: MediaKind.movie, guid: 'local://m-3');
      expect(titleIdentityKeys(localOnly), isEmpty);
    });

    test('appends lowercase edition suffix when editionTitle is non-empty', () {
      final directorsCut = MediaItem.plex(
        id: 'm-ed',
        kind: MediaKind.movie,
        guid: 'plex://movie/5d776824880197001ec9038e',
        editionTitle: "Director's Cut",
        raw: const {
          'Guid': [
            {'id': 'imdb://tt0083658'},
          ],
        },
      );

      expect(titleIdentityKeys(directorsCut), {
        "movie/imdb:tt0083658#ed:director's cut",
        "plex:plex://movie/5d776824880197001ec9038e#ed:director's cut",
      });

      final emptyEdition = MediaItem.plex(
        id: 'm-noed',
        kind: MediaKind.movie,
        editionTitle: '   ',
        raw: const {
          'Guid': [
            {'id': 'imdb://tt0083658'},
          ],
        },
      );
      expect(titleIdentityKeys(emptyEdition), {'movie/imdb:tt0083658'});
    });

    test('returns empty set for non-movie and non-show kinds', () {
      final episode = testMediaItem(
        id: 'ep-1',
        kind: MediaKind.episode,
        parentIndex: 1,
        index: 1,
        guid: 'plex://episode/123',
        raw: const {
          'SeriesProviderIds': {'Imdb': 'tt0903747'},
        },
      );
      expect(titleIdentityKeys(episode), isEmpty);
    });
  });
}
