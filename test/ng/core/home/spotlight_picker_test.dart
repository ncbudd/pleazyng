import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/core/home/spotlight_picker.dart';

import '../../../test_helpers/media_items.dart';

const String _validSummary = 'A compelling feature-length adventure with plenty of descriptive overview text.';

MediaItem _eligibleMovie(String id, {double? rating, int? addedAt, String? guid}) => testMediaItem(
  id: id,
  kind: MediaKind.movie,
  serverId: 's1',
  guid: guid,
  artPath: '/art/$id.jpg',
  summary: _validSummary,
  rating: rating,
  addedAt: addedAt,
);

void main() {
  group('pickSpotlight', () {
    test('filters ineligible items and dedups by homeTitleKey', () {
      final candidates = [
        testMediaItem(
          id: 'ep',
          kind: MediaKind.episode,
          grandparentId: 's1',
          artPath: '/art/ep.jpg',
          summary: _validSummary,
        ),
        testMediaItem(
          id: 'watched-movie',
          kind: MediaKind.movie,
          viewCount: 1,
          artPath: '/art/wm.jpg',
          summary: _validSummary,
        ),
        testMediaItem(
          id: 'watched-show',
          kind: MediaKind.show,
          leafCount: 10,
          viewedLeafCount: 10,
          artPath: '/art/ws.jpg',
          summary: _validSummary,
        ),
        testMediaItem(
          id: 'in-progress',
          kind: MediaKind.movie,
          durationMs: 1000,
          viewOffsetMs: 250,
          artPath: '/art/ip.jpg',
          summary: _validSummary,
        ),
        testMediaItem(id: 'no-art', kind: MediaKind.movie, summary: _validSummary),
        testMediaItem(id: 'short-summary', kind: MediaKind.movie, artPath: '/art/ss.jpg', summary: '   Too short   '),
        _eligibleMovie('valid-1', guid: 'plex://movie/same'),
        _eligibleMovie('valid-1-dup', guid: 'plex://movie/same'),
        testMediaItem(
          id: 'valid-show',
          kind: MediaKind.show,
          serverId: 's1',
          backdropPaths: ['/backdrops/show.jpg'],
          summary: _validSummary,
        ),
      ];

      final picks = pickSpotlight(candidates, day: DateTime(2026, 12, 10), seed: 'profile-1');
      expect(picks.map((i) => i.id).toSet(), {'valid-1', 'valid-show'});
    });

    test('ranks by rating then addedAt into top count*3 pool and caps at count', () {
      final candidates = [
        for (var i = 1; i <= 20; i++) _eligibleMovie('m-$i', rating: i.toDouble(), addedAt: i * 100),
      ];

      final picks = pickSpotlight(candidates, day: DateTime(2026, 12, 10), seed: 'user-a', count: 4);
      expect(picks, hasLength(4));
      // Pool size is 4 * 3 = 12, so only top 12 ratings (9..20) can be selected.
      for (final item in picks) {
        expect(item.rating, greaterThanOrEqualTo(9.0));
      }
    });

    test('is deterministic for the same day and seed, and changes order on a different day', () {
      final pool = [
        for (var i = 1; i <= 12; i++) _eligibleMovie('item-$i', rating: 8.0, addedAt: i),
      ];

      final day1 = DateTime(2026, 12, 10, 9, 30);
      final day1Evening = DateTime(2026, 12, 10, 22, 15);
      final day2 = DateTime(2026, 12, 11, 9, 30);

      final orderDay1A = pickSpotlight(pool, day: day1, seed: 'living-room', count: 12).map((i) => i.id).toList();
      final orderDay1B = pickSpotlight(pool, day: day1Evening, seed: 'living-room', count: 12)
          .map((i) => i.id)
          .toList();
      final orderDay2 = pickSpotlight(pool, day: day2, seed: 'living-room', count: 12).map((i) => i.id).toList();

      expect(orderDay1A, hasLength(12));
      expect(orderDay1B, orderDay1A);
      expect(orderDay2, isNot(orderDay1A));
    });
  });
}
