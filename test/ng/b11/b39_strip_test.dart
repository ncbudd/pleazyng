import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/media/media_item.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/tv/detail/ng_detail_parts.dart';
import 'package:plezy/ng/tv/detail/ng_detail_route.dart';
import 'package:plezy/ng/tv/detail/ng_season_picker.dart';
import 'package:plezy/ng/tv/onboarding/ng_onb_page.dart';

import '../../test_helpers/media_items.dart';
import '../kit/kit_board.dart' show loadNgFonts;
import '../s3c/detail_fixtures.dart';
import '../s3c/s3c_board.dart';

/// Usability pass a58, items 4 and 5: a season change opens the strip on that season's first unwatched episode, in
/// full view; the strip keeps one card of look-ahead; the picker names the season of the focused card.
({MediaItem item, FakeDetailSource source}) _fixture({int watchedUpTo = 10, int s3Watched = 0}) {
  final base = showBoard();
  final eps = base.source.episodesBySeason['ted-s2']!;
  final edited = [for (final e in eps) e.copyWith(viewCount: (e.index ?? 0) <= watchedUpTo ? 1 : 0)];
  final s3 = [
    for (var i = 1; i <= 12; i++)
      testMediaItem(
        id: 'ted-s3e$i',
        kind: MediaKind.episode,
        title: 'Third $i',
        index: i,
        parentIndex: 3,
        parentId: 'ted-s3',
        grandparentTitle: 'Ted Lasso',
        durationMs: 30 * 60000,
        thumbPath: 'art:ted-s2e1.jpg',
        serverId: 's1',
        viewCount: i <= s3Watched ? 1 : 0,
      ),
  ];
  return (
    item: base.item,
    source: FakeDetailSource(
      extrasList: [boardTrailer()],
      watchlist: false,
      seasonsList: base.source.seasonsList,
      episodesBySeason: {'ted-s2': edited, 'ted-s3': s3},
      onDeckItem: edited[watchedUpTo],
    ),
  );
}

Future<void> _pump(WidgetTester tester, ({MediaItem item, FakeDetailSource source}) f) async {
  NgClock.debugNow = () => DateTime(2026, 12, 10, 20, 55);
  addTearDown(() => NgClock.debugNow = null);
  await BoardArt.prepare(
    tester,
    [
      f.item.artPath,
      f.item.clearLogoPath,
      for (final e in f.source.episodesBySeason.values.expand((x) => x)) e.thumbPath,
    ],
    frosts: [f.item.artPath!],
  );
  await pumpCanvas(
    tester,
    NgDetailPage(item: f.item, source: f.source, actions: FakeDetailActions()),
    canvas: tvCanvas,
  );
  await tester.pump();
  await settleArt(tester);
}

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key, {int times = 1}) async {
  for (var i = 0; i < times; i++) {
    await tester.sendKeyEvent(key);
    await tester.pump(const Duration(milliseconds: 400));
  }
}

String? _focusedEpisode() =>
    FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<NgEpisodeCard>()?.episode.id;

void main() {
  setUpAll(() async {
    LocaleSettings.setLocaleSync(AppLocale.en);
    await loadNgFonts();
  });

  testWidgets('choosing another season opens its strip on the first unwatched episode, fully visible', (tester) async {
    await _pump(tester, _fixture(watchedUpTo: 10, s3Watched: 4));
    final board = tester.getRect(find.byKey(s3cBoardKey));
    final scale = board.width / 1200;
    // Season 2 opens on E11.
    expect(find.text('11 · Midnight Train to Royston'), findsOneWidget);
    // Up to the tabs (Season 2's), Right to Season 3.
    await _key(tester, LogicalKeyboardKey.arrowDown, times: 3);
    expect(_focusedEpisode(), 'ted-s2e11');
    await _key(tester, LogicalKeyboardKey.arrowUp);
    await _key(tester, LogicalKeyboardKey.arrowRight);
    await tester.pump(const Duration(milliseconds: 600));
    // Season 3: episodes 1 to 4 are watched, so E5 is first and sits at the content edge, whole.
    final first = find.text('5 · Third 5');
    expect(first, findsOneWidget);
    final left = (tester.getTopLeft(first).dx - board.left) / scale;
    expect(left, closeTo(92, 1), reason: 'the first unwatched episode of the new season opens the strip');
    expect(
      find.text('1 · Third 1'),
      findsNothing,
      reason: 'the watched start of the season is scrolled off, not half shown',
    );
  });

  testWidgets('the strip scrolls with a one-card look-ahead: the card after the focused one is whole in view', (
    tester,
  ) async {
    await _pump(tester, _fixture(watchedUpTo: 0));
    final board = tester.getRect(find.byKey(s3cBoardKey));
    final scale = board.width / 1200;
    await _key(tester, LogicalKeyboardKey.arrowDown, times: 3);
    for (var i = 2; i <= 6; i++) {
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await tester.pump(const Duration(milliseconds: 600));
      expect(_focusedEpisode(), 'ted-s2e$i');
      final next = find.byKey(ValueKey('ng-episode-s1:ted-s2e${i + 1}'));
      expect(next, findsOneWidget);
      final right = (tester.getRect(next).right - board.left) / scale;
      expect(
        right,
        lessThanOrEqualTo(1200 - 24 + 1),
        reason: 'episode ${i + 1} is whole beside the focused episode $i',
      );
    }
  });

  testWidgets('the season picker pill names the season of the focused card while focus is in the strip', (
    tester,
  ) async {
    final seasons = showBoard().source.seasonsList;
    Widget host(int? label) => Scaffold(
      body: NgSeasonSwitcher(
        seasons: [...seasons, ...seasons, ...seasons],
        selected: 1,
        labelIndex: label,
        tabNode: (_) => FocusNode(),
        pillNode: FocusNode(),
        onSelected: (_) {},
      ),
    );
    await pumpCanvas(tester, host(null), canvas: tvCanvas);
    expect(NgSeasonSwitcher.picker([...seasons, ...seasons, ...seasons]), isTrue);
    final before = tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).toList();
    await pumpCanvas(tester, host(2), canvas: tvCanvas);
    final after = tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).toList();
    expect(before, isNot(equals(after)), reason: 'the pill follows the label index');
  });
}
