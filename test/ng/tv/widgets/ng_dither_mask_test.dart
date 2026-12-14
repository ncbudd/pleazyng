import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/ng/tv/widgets/ng_dither_mask.dart';

void main() {
  // S4: the mask IS the three-layer scrim (top vignette, left editorial mask, bottom horizon) at the home-1080 mockup's
  // exact stops, so the numbers below are the mockup's, not the old S2 smoothstep's.
  test('the hero mask is the S4 three-layer scrim: left stops, bottom stops, top vignette', () {
    expect(NgHeroMasks.leftScrim(0), 1);
    // Round-2 values (real bright art washed out under the first set): stronger left and lower areas.
    expect(NgHeroMasks.leftScrim(0.26), closeTo(0.94, 1e-9));
    expect(NgHeroMasks.leftScrim(0.48), closeTo(0.72, 1e-9));
    expect(NgHeroMasks.leftScrim(0.70), closeTo(0.22, 1e-9));
    expect(NgHeroMasks.leftScrim(0.86), 0);
    expect(NgHeroMasks.bottomScrim(1), 1);
    expect(NgHeroMasks.bottomScrim(1 - 0.06), 1);
    expect(NgHeroMasks.bottomScrim(1 - 0.28), closeTo(0.92, 1e-9));
    expect(NgHeroMasks.bottomScrim(1 - 0.52), closeTo(0.45, 1e-9));
    expect(NgHeroMasks.bottomScrim(1 - 0.76), 0);
    expect(NgHeroMasks.topScrim(0), closeTo(0.84, 1e-9));
    expect(NgHeroMasks.topScrim(NgHeroMasks.topMid), closeTo(0.42, 1e-9));
    expect(NgHeroMasks.topScrim(NgHeroMasks.topSpan), 0);
    expect(NgHeroMasks.artShows(0), 0);
    expect(NgHeroMasks.artShows(0.86), closeTo(1, 1e-9));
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
    // No visible step at the bottom: the last 5% of the height changes by under 4% alpha... the bottom scrim is
    // opaque for the last 2%, then eases off at 17 alpha points per 1%.
    expect(NgHeroMasks.bottom(0.97) - NgHeroMasks.bottom(1), lessThan(0.04));
    // The far left edge shows no art at all, at any height.
    for (final y in [0.0, 0.3, 0.6]) {
      expect(NgHeroMasks.alpha(NgHeroMaskKind.sharp, 0.0, y), 0);
    }
  });

  test('the mask pixels are dithered: no long runs of one level across a fade', () {
    const w = 960, h = 264;
    final pixels = NgHeroMasks.pixels(NgHeroMaskKind.sharp, w, h);
    expect(pixels.length, w * h * 4);
    // Along the bottom fade at x = 90% (y 38% to 100%): a plain gradient over ~120 rows would hold each of its
    // levels for a few rows; the dither breaks every level into runs of one or two.
    final column = [
      for (var y = (h * 0.35).round(); y < (h * 0.9).round(); y++) pixels[(y * w + (w * 0.9).round()) * 4 + 3],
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
