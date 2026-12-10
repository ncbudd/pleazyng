import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/core/home/home_cache.dart';
import 'package:plezy/ng/core/home/home_row.dart';

import '../../../test_helpers/media_items.dart';

void main() {
  group('HomeRow', () {
    test('round-trips JSON stripping raw and throws FormatException on unknown enums', () {
      final row = HomeRow(
        id: 'just-added',
        kind: HomeRowKind.justAddedMovies,
        title: 'Just Added Movies',
        shape: HomeCardShape.poster,
        items: [
          testMediaItem(
            id: 'm1',
            kind: MediaKind.movie,
            title: 'Movie One',
            raw: const {'extra': 'ignored'},
          ),
        ],
      );

      final encoded = row.toJson();
      final decoded = HomeRow.fromJson(encoded);

      expect(decoded, row);
      expect(decoded.items.single.raw, isNull);
      expect(decoded.hashCode, row.hashCode);
      expect(row.minItems, 6);

      expect(
        () => HomeRow.fromJson({...encoded, 'kind': 'nonExistentKind'}),
        throwsFormatException,
      );
      expect(
        () => HomeRow.fromJson({...encoded, 'shape': 'unknownShape'}),
        throwsFormatException,
      );
    });
  });

  group('HomeSnapshot and HomeCacheStore', () {
    test('round-trips snapshot through MemoryHomeCacheStore', () async {
      final store = MemoryHomeCacheStore();
      final snapshot = HomeSnapshot(
        savedAt: DateTime.utc(2026, 12, 10, 5, 0),
        spotlight: [
          testMediaItem(id: 'spot-1', kind: MediaKind.movie, title: 'Spotlight', raw: const {'huge': true}),
        ],
        rows: [
          HomeRow(
            id: 'kw',
            kind: HomeRowKind.keepWatching,
            title: 'Keep Watching',
            shape: HomeCardShape.landscape,
            items: [testMediaItem(id: 'kw-1', kind: MediaKind.episode, grandparentId: 's1')],
          ),
        ],
      );

      await store.write('profile-1', snapshot.encode());
      final restored = HomeSnapshot.tryDecode(await store.read('profile-1'));

      expect(restored, isNotNull);
      expect(restored!.savedAt, snapshot.savedAt);
      expect(restored.spotlight.single.id, 'spot-1');
      expect(restored.spotlight.single.raw, isNull);
      expect(restored.rows, snapshot.rows);
    });

    test('tryDecode returns null for null, garbage, or wrong version', () {
      expect(HomeSnapshot.tryDecode(null), isNull);
      expect(HomeSnapshot.tryDecode('not valid json{{{'), isNull);

      final wrongVersion = jsonEncode({
        'version': 2,
        'savedAt': DateTime.utc(2026, 12, 10).toIso8601String(),
        'spotlight': const [],
        'rows': const [],
      });
      expect(HomeSnapshot.tryDecode(wrongVersion), isNull);
    });

    test('FileHomeCacheStore round-trips sanitized profile keys and returns null when missing', () async {
      final tempDir = Directory.systemTemp.createTempSync('plezy_home_cache_test_');
      addTearDown(() => tempDir.deleteSync(recursive: true));

      final store = FileHomeCacheStore(directory: () async => tempDir);
      expect(await store.read('missing/key'), isNull);

      const profileKey = 'server/user name:1';
      final snapshot = HomeSnapshot(
        savedAt: DateTime.utc(2026, 12, 10, 12, 30),
        spotlight: [testMediaItem(id: 's1')],
        rows: const [],
      );

      await store.write(profileKey, snapshot.encode());
      final expectedFile = File(p.join(tempDir.path, 'ng_home', 'server_user_name_1.json'));
      expect(expectedFile.existsSync(), isTrue);

      final decoded = HomeSnapshot.tryDecode(await store.read(profileKey));
      expect(decoded, isNotNull);
      expect(decoded!.spotlight.single.id, 's1');
    });
  });
}
