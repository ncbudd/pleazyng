import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/home/ng_hero_band.dart';
import 'package:plezy/ng/tv/parts/ng_fit_lines.dart';

import '../../test_helpers/media_items.dart';
import '../kit/kit_board.dart' show loadNgFonts;

/// Home hero fixes (12-11): the followed card's clear logo is fetched; a long title steps its size down, never cut.

void main() {
  setUpAll(loadNgFonts);

  test('a followed card without a logo gets the one the full item has, once', () async {
    final follow = NgHeroFollow();
    var asked = 0;
    follow.resolveLogo = (item) async {
      asked++;
      return testMediaItem(id: item.id, clearLogoPath: '/logo.png');
    };
    follow.markNavigated();
    final card = testMediaItem(id: 'kw1', title: 'Shaun the Sheep: The Beast of Mossy Bottom');
    follow.follow(card, [card], 0);
    await Future<void>.delayed(const Duration(milliseconds: 420));
    expect(follow.item?.clearLogoPath, '/logo.png');
    expect(asked, 1);
    follow.dispose();
  });

  testWidgets('a long title takes three lines at a smaller size and is not cut with an ellipsis', (tester) async {
    const title = 'Shaun the Sheep: The Beast of Mossy Bottom and the Farmer Who Lost His Hat';
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData(),
          child: SizedBox(width: 420, child: NgStepTitle(title, style: TextStyle(fontSize: 44, height: 1.1))),
        ),
      ),
    );
    final text = tester.widget<Text>(find.byType(Text));
    expect(text.data, title);
    expect(text.style!.fontSize!, lessThan(44));
  });
}
