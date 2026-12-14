import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import 'ng_obsidian.dart';

/// The adaptive accent: the dominant vibrant colour of the focused item's art, published on [color] (neutral when
/// there is no art, or the art has no colour). The ambient bloom, the card underglow and the progress bars listen to
/// it; nothing else in the chrome is tinted.
///
/// Extraction samples a 40 px wide copy of the art (a ResizeImage over the provider already on screen) and runs a
/// weighted hue histogram, so it is a few hundred microseconds on the UI thread; results are cached per item key and a
/// run of focus moves is debounced ([NgObsidian.accentDebounce]), so a fast D-pad scroll extracts nothing until it rests.
abstract final class NgAccent {
  static final ValueNotifier<Color> color = ValueNotifier<Color>(NgObsidian.neutralAccent);

  static final LinkedHashMap<String, Color> _cache = LinkedHashMap();
  static final Map<String, double> _corner = {};
  static Timer? _debounce;
  static String? _latest;

  /// Focus landed on the item [key] whose art is [provider] (null: it has none). Publishes the accent after the
  /// debounce; a cached item publishes at once.
  ///
  /// With [onCorner] the same small decode also measures the lightness of the clock corner (top-right patch of the art
  /// in a box [artHeight] tall): one decode of one picture feeds both (no second download).
  static void focus(
    String key,
    ImageProvider? provider, {
    void Function(double lightness)? onCorner,
    double artHeight = 540,
  }) {
    _latest = key;
    _debounce?.cancel();
    if (provider == null) {
      _publish(key, NgObsidian.neutralAccent);
      return;
    }
    final known = _cache.remove(key);
    if (known != null) {
      _cache[key] = known;
      _publish(key, known);
      final corner = _corner[key];
      if (corner != null) onCorner?.call(corner);
      return;
    }
    _debounce = Timer(
      NgObsidian.accentDebounce,
      () => unawaited(_extract(key, provider, onCorner: onCorner, artHeight: artHeight)),
    );
  }

  /// Back to neutral (the page with the art went away).
  static void clear() {
    _debounce?.cancel();
    _latest = null;
    if (color.value != NgObsidian.neutralAccent) color.value = NgObsidian.neutralAccent;
  }

  static void _publish(String key, Color value) {
    if (_latest != key) return;
    if (color.value != value) color.value = value;
  }

  static Future<void> _extract(
    String key,
    ImageProvider provider, {
    void Function(double lightness)? onCorner,
    double artHeight = 540,
  }) async {
    Color result = NgObsidian.neutralAccent;
    try {
      final image = await _decode(provider);
      if (image != null) {
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        if (data != null) {
          final rgba = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
          result = fromRgba(rgba) ?? result;
          if (onCorner != null) {
            final lightness = cornerLightness(rgba, image.width, image.height, artHeight: artHeight);
            _corner[key] = lightness;
            if (_latest == key) onCorner(lightness);
          }
        }
        image.dispose();
      }
    } catch (_) {
      // A failed decode is the neutral accent, and is cached so it is not retried on every focus.
    }
    _cache[key] = result;
    while (_cache.length > 240) {
      _corner.remove(_cache.keys.first);
      _cache.remove(_cache.keys.first);
    }
    _publish(key, result);
  }

  /// The one small decode of the art (about 64 px wide) both the accent and the clock-corner tone read.
  static const int sampleWidth = 64;

  /// Mean lightness (0..1) of the top-right clock patch (x 1090..1160 of 1200, y 20..41 of [artHeight]) of the cover-
  /// fitted art in [rgba] ([w] x [h] pixels).
  static double cornerLightness(Uint8List rgba, int w, int h, {double artHeight = 540}) {
    final boxRatio = 1200 / artHeight;
    final visibleH = w / h >= boxRatio ? h.toDouble() : w / boxRatio;
    final top = (h - visibleH) / 2;
    final x0 = (w * 1090 / 1200).floor(), x1 = (w * 1160 / 1200).ceil().clamp(x0 + 1, w);
    final y0 = (top + visibleH * 20 / artHeight).floor(),
        y1 = (top + visibleH * 41 / artHeight).ceil().clamp(y0 + 1, h);
    var sum = 0.0;
    var count = 0;
    for (var y = y0; y < y1; y++) {
      for (var x = x0; x < x1; x++) {
        final i = (y * w + x) * 4;
        if (i + 2 >= rgba.length) continue;
        final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
        sum += (math.max(r, math.max(g, b)) + math.min(r, math.min(g, b))) / 510;
        count++;
      }
    }
    return count == 0 ? 0 : sum / count;
  }

  static Future<ui.Image?> _decode(ImageProvider provider) {
    final done = Completer<ui.Image?>();
    final stream = ResizeImage(provider, width: sampleWidth).resolve(ImageConfiguration.empty);
    late ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        stream.removeListener(listener);
        if (!done.isCompleted) done.complete(info.image.clone());
        info.dispose();
      },
      onError: (_, _) {
        stream.removeListener(listener);
        if (!done.isCompleted) done.complete(null);
      },
    );
    stream.addListener(listener);
    return done.future.timeout(const Duration(seconds: 3), onTimeout: () => null);
  }

  @visibleForTesting
  static void resetForTesting() {
    _debounce?.cancel();
    _cache.clear();
    _corner.clear();
    _latest = null;
    color.value = NgObsidian.neutralAccent;
  }

  /// The dominant vibrant colour of [rgba] pixels (4 bytes each), or null when nothing in it is coloured enough
  /// (a grey or near-black picture). Pixels are weighted by saturation x value in 12 hue buckets; the winning
  /// bucket's average is lifted to a bloom-ready level (saturation 0.55 to 0.9, value 0.62 to 0.95).
  static Color? fromRgba(Uint8List rgba) {
    final weight = List<double>.filled(12, 0);
    final r = List<double>.filled(12, 0), g = List<double>.filled(12, 0), b = List<double>.filled(12, 0);
    for (var i = 0; i + 3 < rgba.length; i += 4) {
      if (rgba[i + 3] < 128) continue;
      final rr = rgba[i] / 255, gg = rgba[i + 1] / 255, bb = rgba[i + 2] / 255;
      final hi = math.max(rr, math.max(gg, bb)), lo = math.min(rr, math.min(gg, bb));
      final v = hi, s = hi == 0 ? 0.0 : (hi - lo) / hi;
      if (s < 0.28 || v < 0.28) continue;
      final w = s * v * s;
      final bucket = (_hue(rr, gg, bb, hi, hi - lo) / 30).floor() % 12;
      weight[bucket] += w;
      r[bucket] += rr * w;
      g[bucket] += gg * w;
      b[bucket] += bb * w;
    }
    var best = 0;
    for (var i = 1; i < 12; i++) {
      if (weight[i] > weight[best]) best = i;
    }
    if (weight[best] < 0.5) return null;
    final avg = Color.from(
      alpha: 1,
      red: r[best] / weight[best],
      green: g[best] / weight[best],
      blue: b[best] / weight[best],
    );
    final hsv = HSVColor.fromColor(avg);
    return hsv.withSaturation(hsv.saturation.clamp(0.55, 0.9)).withValue(hsv.value.clamp(0.62, 0.95)).toColor();
  }

  static double _hue(double r, double g, double b, double max, double delta) {
    if (delta == 0) return 0;
    final h = max == r ? ((g - b) / delta) % 6 : (max == g ? (b - r) / delta + 2 : (r - g) / delta + 4);
    return (h * 60 + 360) % 360;
  }
}
