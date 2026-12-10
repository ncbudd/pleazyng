import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/core/home/home_title_key.dart';

import '../../../test_helpers/media_items.dart';

void main() {
  group('homeTitleKey', () {
    test('episode, season, and show of the same series share a key', () {
      final show = testMediaItem(id: 'show-1', kind: MediaKind.show, serverId: 'srv-a');
      final season = testMediaItem(id: 'season-1', kind: MediaKind.season, parentId: 'show-1', serverId: 'srv-a');
      final episode = testMediaItem(
        id: 'ep-1',
        kind: MediaKind.episode,
        parentId: 'season-1',
        grandparentId: 'show-1',
        serverId: 'srv-a',
      );

      expect(homeTitleKey(show), 'show:srv-a:show-1');
      expect(homeTitleKey(season), 'show:srv-a:show-1');
      expect(homeTitleKey(episode), 'show:srv-a:show-1');
    });

    test('episode and season fall back cleanly when parent ids or serverId are absent', () {
      final episodeWithParentOnly = testMediaItem(id: 'ep-2', kind: MediaKind.episode, parentId: 'show-2');
      final episodeBare = testMediaItem(id: 'ep-3', kind: MediaKind.episode);
      final seasonBare = testMediaItem(id: 'season-3', kind: MediaKind.season);

      expect(homeTitleKey(episodeWithParentOnly), 'show::show-2');
      expect(homeTitleKey(episodeBare), 'show::ep-3');
      expect(homeTitleKey(seasonBare), 'show::season-3');
    });

    test('two movie copies with the same plex guid share a key', () {
      final hdCopy = testMediaItem(
        id: 'movie-hd',
        kind: MediaKind.movie,
        serverId: 'srv-1',
        guid: 'plex://movie/5d776824880197001ec9038e',
      );
      final uhdCopy = testMediaItem(
        id: 'movie-4k',
        kind: MediaKind.movie,
        serverId: 'srv-2',
        guid: 'plex://movie/5d776824880197001ec9038e',
      );

      expect(homeTitleKey(hdCopy), 'guid:plex://movie/5d776824880197001ec9038e');
      expect(homeTitleKey(uhdCopy), homeTitleKey(hdCopy));
    });

    test('non-plex guid falls back to canonical id then globalKey', () {
      final canonicalMovie = testMediaItem(
        id: 'm-1',
        kind: MediaKind.movie,
        serverId: 'srv-1',
        guid: 'com.plexapp.agents.none://12345',
        raw: const {
          'Guid': [
            {'id': 'tmdb://278'},
            {'id': 'imdb://tt0111161'},
          ],
        },
      );
      final bareMovie = testMediaItem(
        id: 'm-2',
        kind: MediaKind.movie,
        serverId: 'srv-1',
        guid: 'local://m-2',
      );
      final keylessClip = testMediaItem(id: 'clip-1', kind: MediaKind.clip);

      expect(homeTitleKey(canonicalMovie), startsWith('id:'));
      expect(homeTitleKey(canonicalMovie), 'id:movie/imdb:tt0111161');
      expect(homeTitleKey(bareMovie), 'item:srv-1:m-2');
      expect(homeTitleKey(keylessClip), 'item:clip-1');
    });
  });
}
