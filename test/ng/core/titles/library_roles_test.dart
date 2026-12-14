import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_backend.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/media/media_library.dart';
import 'package:plezy/ng/core/titles/library_roles.dart';

MediaLibrary _lib(String id, String title, {MediaKind kind = MediaKind.movie, String serverId = 'srv-1'}) =>
    MediaLibrary(id: id, backend: MediaBackend.plex, title: title, kind: kind, serverId: serverId);

void main() {
  group('detectLibraryRole and libraryStem', () {
    test('detects uhd, stereo3d, and standard roles and strips tokens for stem', () {
      expect(detectLibraryRole('Movies4k'), NgLibraryRole.uhd);
      expect(libraryStem('Movies4k'), 'movies');

      expect(detectLibraryRole('Movies 4K'), NgLibraryRole.uhd);
      expect(libraryStem('Movies 4K'), 'movies');

      expect(detectLibraryRole('Movies (UHD)'), NgLibraryRole.uhd);
      expect(libraryStem('Movies (UHD)'), 'movies');

      expect(detectLibraryRole('4K Movies'), NgLibraryRole.uhd);
      expect(libraryStem('4K Movies'), 'movies');

      expect(detectLibraryRole('Movies 2160'), NgLibraryRole.uhd);
      expect(libraryStem('Movies 2160'), 'movies');

      expect(detectLibraryRole('Movies3D'), NgLibraryRole.stereo3d);
      expect(libraryStem('Movies3D'), 'movies');

      expect(detectLibraryRole('Movies - 3D'), NgLibraryRole.stereo3d);
      expect(libraryStem('Movies - 3D'), 'movies');

      expect(detectLibraryRole('Movies SBS'), NgLibraryRole.stereo3d);
      expect(libraryStem('Movies SBS'), 'movies');

      expect(detectLibraryRole('Movies'), NgLibraryRole.standard);
      expect(libraryStem('Movies'), 'movies');

      expect(detectLibraryRole('Kids Movies'), NgLibraryRole.standard);
      expect(libraryStem('Kids Movies'), 'kids movies');

      expect(detectLibraryRole('The 3Days'), NgLibraryRole.standard);
      expect(libraryStem('The 3Days'), 'the 3days');
    });
  });

  group('buildLibraryGroups', () {
    test('groups Movies + Movies4k + Movies3D with standard primary and expected key', () {
      final movies = _lib('1', 'Movies');
      final movies4k = _lib('2', 'Movies4k');
      final movies3d = _lib('3', 'Movies3D');

      final groups = buildLibraryGroups([movies4k, movies, movies3d]);
      expect(groups, hasLength(1));

      final group = groups.single;
      expect(group.key, 'ng-group:srv-1:movie:movies');
      expect(group.kind, MediaKind.movie);
      expect(group.serverId, 'srv-1');
      expect(group.stem, 'movies');
      expect(group.members, [movies4k, movies, movies3d]);
      expect(group.primary, movies);
      expect(group.title, 'Movies');
      expect(group.roleOf(movies), NgLibraryRole.standard);
      expect(group.roleOf(movies4k), NgLibraryRole.uhd);
      expect(group.roleOf(movies3d), NgLibraryRole.stereo3d);
      expect(group.contains(movies4k.globalKey), isTrue);
      expect(group.contains('srv-1:999'), isFalse);
    });

    test('groups TV and TV4k show libraries', () {
      final tv = _lib('10', 'TV', kind: MediaKind.show);
      final tv4k = _lib('11', 'TV4k', kind: MediaKind.show);

      final groups = buildLibraryGroups([tv, tv4k]);
      expect(groups, hasLength(1));
      expect(groups.single.key, 'ng-group:srv-1:show:tv');
      expect(groups.single.primary, tv);
    });

    test('never groups music or photo libraries or lone libraries', () {
      final music = _lib('20', 'Music', kind: MediaKind.artist);
      final music4k = _lib('21', 'Music 4K', kind: MediaKind.artist);
      final photos = _lib('22', 'Photos', kind: MediaKind.photoAlbum);
      final photos3d = _lib('23', 'Photos 3D', kind: MediaKind.photoAlbum);
      final loneMovie = _lib('24', 'Documentaries');

      final groups = buildLibraryGroups([music, music4k, photos, photos3d, loneMovie]);
      expect(groups, isEmpty);
    });

    test('does not group when two standard libraries share the same stem', () {
      final moviesA = _lib('1', 'Movies');
      final moviesB = _lib('2', 'Movies');
      final movies4k = _lib('3', 'Movies 4K');

      expect(buildLibraryGroups([moviesA, moviesB]), isEmpty);
      expect(buildLibraryGroups([moviesA, moviesB, movies4k]), isEmpty);
    });

    test('excludes disabled libraries and still groups remaining 2+ members', () {
      final movies = _lib('1', 'Movies');
      final movies4k = _lib('2', 'Movies4k');
      final movies3d = _lib('3', 'Movies3D');

      final oneDisabled = buildLibraryGroups([movies, movies4k, movies3d], disabled: {movies3d.globalKey});
      expect(oneDisabled, hasLength(1));
      expect(oneDisabled.single.members, [movies, movies4k]);

      final twoDisabled = buildLibraryGroups(
        [movies, movies4k, movies3d],
        disabled: {movies4k.globalKey, movies3d.globalKey},
      );
      expect(twoDisabled, isEmpty);
    });

    test('falls back to first member as primary when no standard member exists', () {
      final movies4k = _lib('2', 'Movies 4K');
      final movies3d = _lib('3', 'Movies 3D');

      final groups = buildLibraryGroups([movies4k, movies3d]);
      expect(groups, hasLength(1));
      expect(groups.single.primary, movies4k);
    });
  });

  group('collapseLibraryGroups and groupContaining', () {
    test('replaces group members at the position of the first member and keeps others unchanged', () {
      final movies = _lib('1', 'Movies');
      final music = _lib('2', 'Music', kind: MediaKind.artist);
      final movies4k = _lib('3', 'Movies4k');
      final tv = _lib('4', 'TV', kind: MediaKind.show);
      final movies3d = _lib('5', 'Movies3D');

      final libs = [movies, music, movies4k, tv, movies3d];
      final groups = buildLibraryGroups(libs);
      final collapsed = collapseLibraryGroups(libs, groups);

      expect(collapsed, hasLength(3));
      expect(collapsed[0], isA<NgMergedLibrary>());
      expect(collapsed[0].key, groups.single.key);
      expect(collapsed[0].title, 'Movies');
      expect(collapsed[0].kind, MediaKind.movie);

      expect(collapsed[1], isA<NgSingleLibrary>());
      expect(collapsed[1].key, music.globalKey);

      expect(collapsed[2], isA<NgSingleLibrary>());
      expect(collapsed[2].key, tv.globalKey);

      expect(groupContaining(groups, movies4k.globalKey), same(groups.single));
      expect(groupContaining(groups, tv.globalKey), isNull);
    });
  });
}
