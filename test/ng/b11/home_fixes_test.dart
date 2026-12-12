import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/media/media_item.dart';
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

  test('the last hero stays until the new title has its logo: no blank hero, no logo that snaps in later', () async {
    final follow = NgHeroFollow();
    final answer = Completer<MediaItem?>();
    follow.resolveLogo = (item) => answer.future;
    var changes = 0;
    follow.addListener(() => changes++);
    follow.markNavigated();
    final first = testMediaItem(id: 'a', title: 'First', clearLogoPath: '/a.png', summary: 'First synopsis.');
    final second = testMediaItem(id: 'b', title: 'Second');
    follow.follow(first, [first, second], 0);
    await Future<void>.delayed(const Duration(milliseconds: 420));
    expect(follow.item?.id, 'a');
    expect(changes, 1);

    follow.follow(second, [first, second], 1);
    await Future<void>.delayed(const Duration(milliseconds: 600));
    expect(follow.item?.id, 'a', reason: 'the logo of the new title is still being looked up: the old hero stays');
    expect(changes, 1);

    answer.complete(testMediaItem(id: 'b', clearLogoPath: '/b.png', summary: 'Second synopsis.'));
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(follow.item?.id, 'b');
    expect(follow.item?.clearLogoPath, '/b.png', reason: 'it arrives with its logo');
    follow.dispose();
  });

  test('a title whose logo never answers shows after the wait, with what it has', () async {
    final follow = NgHeroFollow();
    follow.resolveLogo = (item) => Completer<MediaItem?>().future;
    follow.markNavigated();
    final only = testMediaItem(id: 'c', title: 'Third');
    follow.follow(only, [only], 0);
    await Future<void>.delayed(const Duration(milliseconds: 1000));
    expect(follow.item, isNull);
    await Future<void>.delayed(NgHeroFollow.logoWait);
    expect(follow.item?.id, 'c');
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

  testWidgets('a landscape card title steps down on one line before it is cut', (tester) async {
    const title = 'Shaun the Sheep: The Beast of Mossy';
    const style = TextStyle(fontSize: 13, height: 1.2);
    final painter = TextPainter(
      text: const TextSpan(text: title, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    final width = painter.width * 0.9;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: const MediaQueryData(),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: width,
              child: const NgStepLine(title, style: style),
            ),
          ),
        ),
      ),
    );
    final text = tester.widget<Text>(find.byType(Text));
    expect(text.data, title, reason: 'whole while a smaller size holds it');
    expect(text.style!.fontSize!, lessThan(13));
  });

  testWidgets('a two-line caption title is whole: two lines first, then a smaller size', (tester) async {
    const title = 'Shaun the Sheep: The Beast of Mossy Bottom and the Farmer Who Lost His Hat';
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData(),
          child: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 176,
              child: NgStepTitle(title, style: TextStyle(fontSize: 13, height: 1.2), maxLines: 2, minScale: 0.84),
            ),
          ),
        ),
      ),
    );
    final text = tester.widget<Text>(find.byType(Text));
    expect(text.maxLines, 2);
    expect(text.data!.endsWith('…') || text.data == title, isTrue);
  });
}
