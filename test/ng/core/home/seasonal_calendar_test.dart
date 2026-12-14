import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/core/home/seasonal_calendar.dart';

import '../../../test_helpers/media_items.dart';

void main() {
  group('SeasonalCalendar', () {
    const calendar = SeasonalCalendar();

    test('resolves built-in seasonal windows on boundary and interior dates', () {
      expect(calendar.activeOn(DateTime(2026, 12, 24))?.id, 'christmas');
      expect(calendar.activeOn(DateTime(2026, 11, 20))?.id, 'christmas');
      expect(calendar.activeOn(DateTime(2026, 11, 19))?.id, 'thanksgiving');
      expect(calendar.activeOn(DateTime(2026, 7, 4))?.id, 'summer');
      expect(calendar.activeOn(DateTime(2026, 3, 3)), isNull);
      expect(calendar.activeOn(DateTime(2026, 10, 31))?.id, 'halloween');
      expect(calendar.activeOn(DateTime(2026, 2, 14))?.id, 'valentines');
      expect(calendar.activeOn(DateTime(2026, 2, 15)), isNull);
    });

    test('supports windows wrapping across the new year', () {
      const wrapWindow = SeasonalWindow(
        id: 'newyear',
        startMonth: 12,
        startDay: 28,
        endMonth: 1,
        endDay: 5,
        keywords: ['winter'],
      );
      const customCalendar = SeasonalCalendar([wrapWindow]);

      expect(customCalendar.activeOn(DateTime(2026, 12, 27)), isNull);
      expect(customCalendar.activeOn(DateTime(2026, 12, 28))?.id, 'newyear');
      expect(customCalendar.activeOn(DateTime(2026, 12, 31))?.id, 'newyear');
      expect(customCalendar.activeOn(DateTime(2027, 1, 1))?.id, 'newyear');
      expect(customCalendar.activeOn(DateTime(2027, 1, 5))?.id, 'newyear');
      expect(customCalendar.activeOn(DateTime(2027, 1, 6)), isNull);
    });
  });

  group('seasonalTextMatches', () {
    test('matches whole words case-insensitively and rejects substrings', () {
      const keywords = ['christmas', 'holiday', 'holidays', 'xmas'];

      expect(seasonalTextMatches('A Christmas Carol', keywords), isTrue);
      expect(seasonalTextMatches('XMAS Specials', keywords), isTrue);
      expect(seasonalTextMatches('Best Holiday!', keywords), isTrue);
      expect(seasonalTextMatches('Christmastime', keywords), isFalse);
      expect(seasonalTextMatches('Preholiday Prep', keywords), isFalse);
      expect(seasonalTextMatches('', keywords), isFalse);
      expect(seasonalTextMatches('Christmas', const []), isFalse);
    });

    test('matches around apostrophes and punctuation', () {
      expect(seasonalTextMatches("Valentine's Day", const ['valentine', 'valentines', 'romance']), isTrue);
      expect(seasonalTextMatches('Spooky-Fun', const ['halloween', 'spooky']), isTrue);
      expect(seasonalTextMatches('Midsummer Night', const ['summer']), isFalse);
    });
  });

  group('seasonalItemMatches', () {
    final christmas = defaultSeasonalWindows.firstWhere((window) => window.id == 'christmas');

    test('matches title, genres, collections, or labels', () {
      final byTitle = testMediaItem(id: 'm1', kind: MediaKind.movie, title: 'National Lampoon Christmas Vacation');
      final byGenre = testMediaItem(id: 'm2', kind: MediaKind.movie, title: 'Elf', genres: ['Comedy', 'Holiday']);
      final byCollection = testMediaItem(
        id: 'm3',
        kind: MediaKind.movie,
        title: 'Die Hard',
        collections: ['Xmas Classics'],
      );
      final byLabel = testMediaItem(id: 'm4', kind: MediaKind.movie, title: 'Gremlins', labels: ['holidays']);
      final noMatch = testMediaItem(
        id: 'm5',
        kind: MediaKind.movie,
        title: 'Christmastime Blues',
        genres: ['Drama'],
        collections: ['Winter'],
        labels: ['favorites'],
      );

      expect(seasonalItemMatches(byTitle, christmas), isTrue);
      expect(seasonalItemMatches(byGenre, christmas), isTrue);
      expect(seasonalItemMatches(byCollection, christmas), isTrue);
      expect(seasonalItemMatches(byLabel, christmas), isTrue);
      expect(seasonalItemMatches(noMatch, christmas), isFalse);
    });
  });
}
