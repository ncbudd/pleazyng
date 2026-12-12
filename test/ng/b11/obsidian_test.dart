import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/home/ng_home_cards.dart';
import 'package:plezy/ng/tv/theme/ng_accent.dart';
import 'package:plezy/ng/tv/theme/ng_obsidian.dart';
import 'package:plezy/ng/tv/theme/ng_tokens.dart';
import 'package:plezy/ng/tv/widgets/ng_ambient.dart';
import 'package:plezy/ng/tv/widgets/ng_surfaces.dart';

/// S4 "Obsidian Cinema and Adaptive Liquid Glass": the accent extraction and its neutral fallback, the focus ring
/// with its canvas-coloured gap, the tokens. (The Recommended / Browse header pills are pinned in
/// test/ng/tv/library/ng_library_screen_test.dart.)

Uint8List _solid(int r, int g, int b, {int count = 64, int a = 255}) =>
    Uint8List.fromList([for (var i = 0; i < count; i++) ...[r, g, b, a]]);

void main() {
  setUp(NgAccent.resetForTesting);

  group('accent extraction', () {
    test('a saturated picture gives its colour, lifted to a bloom-ready level', () {
      final c = NgAccent.fromRgba(_solid(20, 90, 230))!;
      final hsv = HSVColor.fromColor(c);
      expect(hsv.hue, closeTo(HSVColor.fromColor(const Color.fromARGB(255, 20, 90, 230)).hue, 3));
      expect(hsv.saturation, inInclusiveRange(0.55, 0.9));
      expect(hsv.value, inInclusiveRange(0.62, 0.95));
    });

    test('the dominant hue wins over a small patch of another', () {
      final bytes = Uint8List.fromList([..._solid(230, 40, 40, count: 80), ..._solid(40, 200, 60, count: 10)]);
      final c = NgAccent.fromRgba(bytes)!;
      expect(c.r, greaterThan(c.g));
    });

    test('no colour in the art (grey, near-black, transparent) gives null, so the accent stays neutral', () {
      expect(NgAccent.fromRgba(_solid(128, 128, 128)), isNull);
      expect(NgAccent.fromRgba(_solid(10, 12, 14)), isNull);
      expect(NgAccent.fromRgba(_solid(230, 40, 40, a: 0)), isNull);
      expect(NgAccent.fromRgba(Uint8List(0)), isNull);
    });

    test('no art at all publishes the neutral accent and clears a colour that was showing', () {
      NgAccent.color.value = const Color(0xFFFF0000);
      NgAccent.focus('item-without-art', null);
      expect(NgAccent.color.value, NgObsidian.neutralAccent);
      NgAccent.color.value = const Color(0xFF00FF00);
      NgAccent.clear();
      expect(NgAccent.color.value, NgObsidian.neutralAccent);
    });

    testWidgets('art with colour is extracted after the debounce, cached, and a colourless picture falls back', (
      tester,
    ) async {
      Future<ui.Image> image(Color color) async {
        final recorder = ui.PictureRecorder();
        Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 16, 16), Paint()..color = color);
        return recorder.endRecording().toImage(16, 16);
      }

      Future<ImageProvider> provider(Color color) async {
        final data = await (await image(color)).toByteData(format: ui.ImageByteFormat.png);
        return MemoryImage(data!.buffer.asUint8List());
      }

      final blue = (await tester.runAsync(() => provider(const Color(0xFF1E5AE6))))!;
      final grey = (await tester.runAsync(() => provider(const Color(0xFF808080))))!;

      Future<void> settle(bool Function() done) async {
        await tester.pump(NgObsidian.accentDebounce + const Duration(milliseconds: 10));
        for (var i = 0; i < 40 && !done(); i++) {
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
          await tester.pump(const Duration(milliseconds: 16));
        }
      }

      NgAccent.focus('blue', blue);
      // Debounced: nothing yet.
      expect(NgAccent.color.value, NgObsidian.neutralAccent);
      await settle(() => NgAccent.color.value != NgObsidian.neutralAccent);
      expect(NgAccent.color.value, isNot(NgObsidian.neutralAccent));
      final got = NgAccent.color.value;
      expect(got.b, greaterThan(got.r));

      // Cached: focusing it again publishes at once, with no debounce.
      NgAccent.color.value = NgObsidian.neutralAccent;
      NgAccent.focus('blue', blue);
      expect(NgAccent.color.value, got);

      NgAccent.color.value = const Color(0xFFFF0000);
      NgAccent.focus('grey', grey);
      await settle(() => NgAccent.color.value != const Color(0xFFFF0000));
      expect(NgAccent.color.value, NgObsidian.neutralAccent);
    });
  });

  group('focus ring', () {
    /// Renders the ring painter for a 40 x 40 card at a 10 px margin and returns the pixel at each distance.
    Future<Map<String, Color>> sample(WidgetTester tester) async {
      return (await tester.runAsync(() async {
        const painter = NgFocusRingPainter(radius: 0.001, width: 2, gap: 3);
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder);
        canvas.drawRect(const Rect.fromLTWH(0, 0, 80, 80), Paint()..color = const Color(0xFF336699));
        canvas.translate(20, 20);
        painter.paint(canvas, const Size(40, 40));
        final image = await recorder.endRecording().toImage(80, 80);
        final data = (await image.toByteData())!;
        Color at(int x, int y) {
          final i = (y * 80 + x) * 4;
          return Color.fromARGB(data.getUint8(i + 3), data.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2));
        }

        // Left edge of the card is x = 20: the gap is x 17..19, the ring x 15..16, beyond that the backdrop.
        return {
          'art': at(21, 40),
          'gap': at(18, 40),
          'ring': at(16, 40),
          'beyond': at(13, 40),
        };
      }))!;
    }

    testWidgets('a 2 dp white ring sits outside a 3 dp canvas-coloured gap, never touching the art', (tester) async {
      final px = await sample(tester);
      expect(NgObsidian.focusRingWidth, 1.6);
      expect(NgObsidian.focusRingGap, 1.25);
      expect(px['art'], const Color(0xFF336699));
      // The gap is the canvas colour, so the artwork never bleeds into the outline.
      expect(px['gap'], NgObsidian.canvas);
      // The ring is white at 92% over the backdrop.
      final ring = px['ring']!;
      expect(ring.r * 255, greaterThan(230));
      expect(ring.g * 255, greaterThan(235));
      expect(ring.b * 255, greaterThan(240));
      // Beyond the ring the page shows through untouched.
      expect(px['beyond'], const Color(0xFF336699));
    });

    test('the S5 focus set: ring 1.6 dp, gap 1.25 dp, scale 1.03, resting cards at 84% brightness', () {
      final f = NgTokens.tv.focus;
      expect(f.cardRingWidth, 1.6);
      expect(f.cardGap, 1.25);
      expect(f.cardScale, 1.03);
      expect(f.restBrightness, 0.84);
      expect(f.sheen, isFalse);
      expect(f.ring.a, closeTo(0.95, 0.01));
    });
  });

  test('tokens: obsidian canvas, platinum text, Inter, the spring curve', () {
    final t = NgTokens.tv;
    expect(t.base, const Color(0xFF07080B));
    expect(t.textPrimary, const Color(0xFFF5F7FA));
    expect(t.textTertiary, const Color(0xFFA8B0BC));
    expect(t.fontFamily, 'Inter');
    expect(NgObsidian.spring, const Cubic(0.22, 1, 0.36, 1));
    expect(NgObsidian.bloomFade, const Duration(milliseconds: 450));
    expect(NgObsidian.heroCrossfade, const Duration(milliseconds: 350));
    expect(NgObsidian.kenBurns, const Duration(seconds: 28));
    expect(NgObsidian.kenBurnsScale, 1.045);
  });

  test('a focused card (scale + ring + gap) never reaches its neighbour in a row or grid', () {
    final f = NgTokens.tv.focus;
    final tokens = NgTokens.tv;
    final landscape = tokens.landscapeSize.width;
    final poster = tokens.gridPosterSize.width;
    double reach(double width, double scale) => width * (scale - 1) / 2 + f.cardGap + f.cardRingWidth;
    expect(reach(landscape, f.landscapeCardScale), lessThan(NgHomeCard.bandGap - 4));
    expect(reach(poster, f.cardScale), lessThan(tokens.cardGap - 4));
  });

  test('the Ken Burns drift is eased, loops, and only ever scales between 1.0 and 1.045', () {
    expect(NgKenBurns.at(0).scale, closeTo(1, 1e-9));
    expect(NgKenBurns.at(0.5).scale, closeTo(1.045, 1e-9));
    expect(NgKenBurns.at(1).scale, closeTo(1, 1e-9));
    for (var i = 0; i <= 100; i++) {
      expect(NgKenBurns.at(i / 100).scale, inInclusiveRange(1, 1.045));
    }
  });

  testWidgets('the card underglow takes the accent; the progress bar fill is the accent only when focused', (
    tester,
  ) async {
    NgAccent.color.value = const Color(0xFF22AA66);
    final glow = NgTokens.tv.focus.cardGlowFor(NgAccent.color.value);
    expect(glow.first.color.r, closeTo(const Color(0xFF22AA66).r, 0.01));
    await tester.pumpWidget(
      const Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            SizedBox(width: 100, child: NgProgressBar(fraction: 0.5, focused: true)),
            SizedBox(width: 100, child: NgProgressBar(fraction: 0.5)),
          ],
        ),
      ),
    );
    final fills = tester
        .widgetList<DecoratedBox>(find.descendant(of: find.byType(FractionallySizedBox), matching: find.byType(DecoratedBox)))
        .map((d) => (d.decoration as BoxDecoration).color)
        .toList();
    expect(fills.first, const Color(0xFF22AA66));
    expect(fills.last, isNot(const Color(0xFF22AA66)));
  });
}
