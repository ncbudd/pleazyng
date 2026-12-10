import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/widgets/ng_dither_mask.dart';

void main() {
  test('the hero masks follow the S2 recipe: tone .78 at the left edge, .55 at half, none from 72%', () {
    expect(NgHeroMasks.artShows(0), closeTo(0.22, 1e-9));
    expect(NgHeroMasks.artShows(0.5), closeTo(0.45, 1e-9));
    expect(NgHeroMasks.artShows(0.72), closeTo(1, 1e-9));
    expect(NgHeroMasks.frostShare(0.4), 1);
    expect(NgHeroMasks.frostShare(0.8), 0);
    expect(NgHeroMasks.bottom(0.2), 1);
    expect(NgHeroMasks.bottom(1), 0);
    // Frost and sharp art add up to what the tone lets through (away from the clock).
    for (final x in [0.1, 0.55, 0.6, 0.65]) {
      final sum = NgHeroMasks.alpha(NgHeroMaskKind.frost, x, 0.5) + NgHeroMasks.alpha(NgHeroMaskKind.sharp, x, 0.5);
      expect(sum, closeTo(NgHeroMasks.artShows(x) * NgHeroMasks.bottom(0.5), 1e-9));
    }
  });

  test('the mask pixels are dithered: no long runs of one level across a fade', () {
    const w = 960, h = 264;
    final pixels = NgHeroMasks.pixels(NgHeroMaskKind.sharp, w, h);
    expect(pixels.length, w * h * 4);
    // Along the bottom fade at x = 75% (y 55% to 100%): a plain gradient over ~120 rows would hold each of its
    // levels for a few rows; the dither breaks every level into runs of one or two.
    final column = [for (var y = (h * 0.6).round(); y < h; y++) pixels[(y * w + (w * 0.75).round()) * 4 + 3]];
    var longest = 1, run = 1;
    for (var i = 1; i < column.length; i++) {
      run = column[i] == column[i - 1] ? run + 1 : 1;
      if (run > longest) longest = run;
    }
    expect(longest, lessThanOrEqualTo(4));
    // And the fade still runs from (nearly) opaque to clear.
    expect(column.first, greaterThan(200));
    expect(column.last, lessThan(3));
  });
}
