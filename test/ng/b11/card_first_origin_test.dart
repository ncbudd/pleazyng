import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/theme/ng_obsidian.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';
import 'package:plezy/ng/tv/widgets/ng_surfaces.dart';

void main() {
  Alignment originAt(WidgetTester tester, Key key) => tester
      .widget<AnimatedScale>(find.descendant(of: find.byKey(key), matching: find.byType(AnimatedScale)))
      .alignment;

  Widget row(double x, {bool focused = true}) => MaterialApp(
    home: Align(
      alignment: Alignment.topLeft,
      child: Row(
        children: [
          SizedBox(width: x),
          NgCardFrame(
            key: const Key('c'),
            size: const Size(100, 150),
            radius: 8,
            focused: focused,
            child: const SizedBox(),
          ),
        ],
      ),
    ),
  );

  testWidgets('every card grows from its centre: no origin switch wherever the card sits, or when it moves', (
    tester,
  ) async {
    await tester.pumpWidget(row(104));
    await tester.pumpWidget(row(104));
    expect(originAt(tester, const Key('c')), Alignment.center);
    // The same card scrolled to another x (a row sliding) keeps its origin through the whole move.
    for (final x in [104.0, 60.0, 0.0, 400.0]) {
      await tester.pumpWidget(row(x));
      expect(originAt(tester, const Key('c')), Alignment.center);
    }
  });

  testWidgets('the scale and the row scroll share one clock and curve', (tester) async {
    await tester.pumpWidget(row(104));
    final scale = tester.widget<AnimatedScale>(find.byType(AnimatedScale));
    expect(scale.duration, NgTokens.tv.rowScroll);
    expect(scale.curve, Curves.easeOutCubic);
  });

  test('a focused first card keeps >= 16 dp between its ring and the rail divider', () {
    final t = NgTokens.tv;
    final f = t.focus;
    // Widest card that can start a row: the band's landscape and the poster sizes.
    for (final width in [t.landscapeSize.width, t.posterSize.width, t.gridPosterSize.width]) {
      for (final scale in [f.cardScale, f.landscapeCardScale]) {
        final reach = width * (scale - 1) / 2 + f.cardGap + f.cardRingWidth;
        final clear = (t.contentLeft + NgObsidian.leadInset) - reach - t.railRestWidth;
        expect(clear, greaterThanOrEqualTo(16), reason: 'width $width scale $scale');
      }
    }
  });

  testWidgets('golden: a focused first poster beside the rail divider', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(400, 300);
    addTearDown(tester.view.reset);
    final t = NgTokens.tv;
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: ColoredBox(
          color: NgObsidian.canvas,
          child: Stack(
            children: [
              Positioned(
                left: t.railRestWidth - 1,
                top: 0,
                bottom: 0,
                width: 1,
                child: const ColoredBox(color: Color(0x33FFFFFF)),
              ),
              Positioned(
                left: t.contentLeft + NgObsidian.leadInset,
                top: 60,
                child: NgCardFrame(
                  size: const Size(100, 150),
                  radius: 8,
                  focused: true,
                  child: const ColoredBox(color: Color(0xFF445566)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(find.byType(MaterialApp), matchesGoldenFile('../goldens/b37-focused-first-poster.png'));
  });
}
