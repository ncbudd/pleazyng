import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/widgets/ng_dither_mask.dart';

void main() {
  test('the hero mask leaves the left flat, dissolves the art in, and fades the bottom away completely', () {
    expect(NgHeroMasks.artShows(0), 0);
    expect(NgHeroMasks.artShows(NgHeroMasks.leftFrom), 0);
    expect(NgHeroMasks.artShows(NgHeroMasks.leftTo), closeTo(1, 1e-9));
    expect(NgHeroMasks.artShows(0.9), 1);
    // Monotone across the dissolve (no ridge).
    var last = 0.0;
    for (var i = 0; i <= 100; i++) {
      final v = NgHeroMasks.artShows(i / 100);
      expect(v, greaterThanOrEqualTo(last));
      last = v;
    }
    expect(NgHeroMasks.bottom(0.2), 1);
    expect(NgHeroMasks.bottom(1), 0);
    // No visible step at the bottom: the last 5% of the height changes by under 4% alpha.
    expect(NgHeroMasks.bottom(0.95) - NgHeroMasks.bottom(1), lessThan(0.04));
    // The text column (left 4%, any height; the dissolve reaches further left than before) shows no art at all.
    for (final y in [0.0, 0.3, 0.6]) {
      expect(NgHeroMasks.alpha(NgHeroMaskKind.sharp, 0.04, y), 0);
    }
  });

  test('the mask pixels are dithered: no long runs of one level across a fade', () {
    const w = 960, h = 264;
    final pixels = NgHeroMasks.pixels(NgHeroMaskKind.sharp, w, h);
    expect(pixels.length, w * h * 4);
    // Along the bottom fade at x = 90% (y 38% to 100%): a plain gradient over ~120 rows would hold each of its
    // levels for a few rows; the dither breaks every level into runs of one or two.
    final column = [
      for (var y = (h * 0.5).round(); y < (h * 0.9).round(); y++) pixels[(y * w + (w * 0.9).round()) * 4 + 3],
    ];
    var longest = 1, run = 1;
    for (var i = 1; i < column.length; i++) {
      run = column[i] == column[i - 1] ? run + 1 : 1;
      if (run > longest) longest = run;
    }
    expect(longest, lessThanOrEqualTo(4));
    // And the fade still runs from (nearly) opaque to clear.
    expect(column.first, greaterThan(200));
    expect(pixels[((h - 1) * w + (w * 0.9).round()) * 4 + 3], lessThan(3));
  });
}
