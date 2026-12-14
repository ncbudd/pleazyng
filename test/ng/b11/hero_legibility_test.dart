import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_kind.dart';
import 'package:plezy/ng/core/home/home_row.dart';
import 'package:plezy/ng/tv/focus/ng_focus_key.dart';
import 'package:plezy/ng/tv/home/ng_captions.dart';
import 'package:plezy/ng/tv/home/ng_hero_band.dart';
import 'package:plezy/ng/tv/home/ng_home_cards.dart';
import 'package:plezy/ng/tv/home/ng_spotlight.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';

import '../../test_helpers/media_items.dart';
import '../harness/ng_tv_harness.dart';

final _root = NgFocusKey('legibility-test');
NgFocusKey _row(int r) => _root.child('row:$r');
NgFocusKey _item(int r, int i) => _row(r).child('item:$i');

double _opacityOf(WidgetTester tester, String rowId) {
  final element = find.byKey(ValueKey('ng-row-$rowId')).evaluate().single;
  var opacity = -1.0;
  element.visitAncestorElements((a) {
    final w = a.widget;
    if (w is Opacity) {
      opacity = w.opacity;
      return false;
    }
    return true;
  });
  return opacity;
}

void main() {
  testWidgets('a row scrolled above the focused row is faded out, so its caption never shows over the hero text', (
    tester,
  ) async {
    final items = [for (var i = 0; i < 3; i++) testMediaItem(id: 'm$i', kind: MediaKind.movie, title: 'Movie $i')];
    await pumpNgTv(
      tester,
      Material(
        color: NgTokens.tv.base,
        child: NgBandRows(
          rows: [
            NgBandRow(id: 'a', title: 'First row', shape: HomeCardShape.landscape, items: items),
            NgBandRow(id: 'b', title: 'Second row', shape: HomeCardShape.poster, items: items),
            NgBandRow(id: 'c', title: 'Third row', shape: HomeCardShape.poster, items: items),
            // Enough rows below that the page really scrolls when the second row is focused.
            for (final id in ['d', 'e', 'f', 'g'])
              NgBandRow(id: id, title: 'Row $id', shape: HomeCardShape.poster, items: items),
          ],
          left: 120,
          rowsTop: 200,
          rowKey: _row,
          itemKey: _item,
          onKey: (r, i, key) => false,
          cardBuilder: (context, row, r, i, card) => NgHomeCard(
            item: row.items[i],
            shape: row.shape,
            size: card.size,
            focusKey: card.focusKey,
            onKey: card.onKey,
            onFocused: card.onFocused,
            artwork: const ColoredBox(color: Color(0xFF222222)),
          ),
        ),
      ),
    );
    ngTvController.focus(_item(0, 0));
    await tester.pump(const Duration(seconds: 1));
    expect(_opacityOf(tester, 'a'), 1);
    expect(_opacityOf(tester, 'b'), 1);
    tester.state<NgBandRowsState>(find.byType(NgBandRows)).focusRow(1);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(_opacityOf(tester, 'a'), 0, reason: 'the passed row must not draw above the band');
    expect(_opacityOf(tester, 'b'), 1);
    expect(_opacityOf(tester, 'c'), 1);
    // The row title and the focused card's ring and glow room keep at least 10 dp apart (the title line is 20 dp tall in its 26 dp box).
    final title = tester.getRect(find.text('Second row'));
    final card = tester.getRect(
      find.descendant(of: find.byKey(const ValueKey('ng-row-b')), matching: find.byType(NgHomeCard)).first,
    );
    final tokens = NgTokens.tv;
    final grow = card.height * (tokens.focus.cardScale - 1) / 2;
    final ring = tokens.focus.cardRingWidth + tokens.focus.cardKeylineWidth;
    expect(card.top - grow - ring - (title.top + 20), greaterThanOrEqualTo(10));
    // And back up: the first row returns.
    tester.state<NgBandRowsState>(find.byType(NgBandRows)).focusRow(0);
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(_opacityOf(tester, 'a'), 1);
  });

  // S4 moved the main scrims into the art's dithered mask at the mockup's stops (see ng_dither_mask_test); the extra
  // shade here is a light 30% behind the text column and the top one is gone (the mask's top vignette covers it).
  test('hero scrims: a light extra 30% behind the text feathered over 460 dp, eased to zero', () {
    expect(NgHeroScrims.leftOpacity, closeTo(0.30, 0.03));
    expect(NgHeroScrims.leftFeather, 460);
    expect(NgHeroScrims.topHeight, 0);
    expect(NgHeroScrims.topOpacity, 0);
    expect(NgHeroScrims.fall(0), 1);
    expect(NgHeroScrims.fall(1), 0);
    expect(NgHeroScrims.fall(0.5), closeTo(0.5, 1e-9));
  });

  test('the hero art box reaches the first row with room to fade out and the text ends 16 dp above the row title', () {
    expect(NgSpotlightBackdrop.boxHeight, greaterThanOrEqualTo(NgSpotlightLayout.height + 150));
    // Synopsis top + two 18 dp lines + the band shift = the row title minus 16.
    final bottom = NgSpotlightLayout.synopsisTop + NgSpotlightLayout.bandShift + 2 * 18;
    expect(NgSpotlightLayout.height - bottom, 16);
  });

  test('meta line order: year, rating, runtime, genre, then the progress last', () {
    final movie = testMediaItem(
      id: 'm',
      kind: MediaKind.movie,
      title: 'Film',
      year: 2026,
      contentRating: 'PG',
      durationMs: 80 * 60000,
      viewOffsetMs: 11 * 60000,
      genres: const ['Comedy'],
    );
    expect(NgCaptions.heroMeta(movie), '2026 · PG · 1h 20m · Comedy · 1h 9m left');
    expect(NgCaptions.heroMeta(movie, library: true), '2026 · PG · 1h 20m · Comedy · 1h 9m left');
  });
}
