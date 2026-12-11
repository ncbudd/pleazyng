import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// The hero's soft edges, as an alpha mask baked once into a bitmap with dithering, so a fade can never show bands (a
/// smooth gradient over a few 8-bit levels draws visible rings on a TV; 12-10 decision). The S2 home board's look:
/// a flat page on the left (no blurred copy of the art behind the text), the art dissolving into it between
/// [NgHeroMasks.leftFrom] and [NgHeroMasks.leftTo] of the width, and the bottom dissolving into the page from
/// [NgHeroMasks.fadeFrom] of the height, so no edge of the picture is ever visible.
enum NgHeroMaskKind {
  /// The art, dissolved into the page on the left and at the bottom.
  sharp,
}

abstract final class NgHeroMasks {
  /// Where the left dissolve starts and ends (fractions of the art box's width): nothing before, all of it after.
  static const double leftFrom = 0.05;
  static const double leftTo = 0.88;

  /// Where the bottom fade starts (a fraction of the art box's height); it is gone at the bottom edge.
  static const double fadeFrom = 0.28;

  static double _smooth(double e0, double e1, double x) {
    final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  /// Quintic smootherstep: zero slope and zero curvature at both ends, so a long fade has no visible start or end.
  static double _smoother(double e0, double e1, double x) {
    final t = ((x - e0) / (e1 - e0)).clamp(0.0, 1.0);
    return t * t * t * (t * (t * 6 - 15) + 10);
  }

  /// How much of the art shows at [x] (0 to 1 across the box): none on the flat left, all of it on the right.
  static double artShows(double x) {
    // One smoothstep: the art reaches full brightness by [leftTo] (R8: a long left fade, not a dim picture).
    return _smoother(leftFrom, leftTo, x);
  }

  /// The bottom fade at [y] (0 to 1 down the box), eased twice so it leaves no visible edge.
  static double bottom(double y) {
    // A long, smooth fade, fully gone at the bottom edge whatever the picture's shape (the box is the hero area).
    final t = ((y - fadeFrom) / (1 - fadeFrom)).clamp(0.0, 1.0);
    final s = t * t * t * (t * (t * 6 - 15) + 10);
    return 1 - s;
  }

  /// A smooth shade along the top edge (R9 P4+): the art dims by up to 58% at the very top (R7: the clock corner) and is back to full
  /// brightness by 90 dp of the 300 dp box, so the tabs, pills and clock read on bright art. Baked into the dithered
  /// mask, so it cannot band.
  static double topShade(double y) => 1 - 0.58 * (1 - _smooth(0, 0.155, y));

  /// The mask's alpha at ([x], [y]) before dithering.
  static double alpha(NgHeroMaskKind kind, double x, double y) => artShows(x) * bottom(y) * topShade(y);

  /// Interleaved gradient noise (Jimenez 2014): blue-ish, in [0, 1), the same for the same pixel every time.
  static double noise(int x, int y) {
    final f = 0.06711056 * x + 0.00583715 * y;
    final g = 52.9829189 * (f - f.floorToDouble());
    return g - g.floorToDouble();
  }

  /// RGBA pixels of a [width] x [height] mask: black, with the dithered alpha (one 8-bit level of noise).
  static Uint8List pixels(NgHeroMaskKind kind, int width, int height) {
    final out = Uint8List(width * height * 4);
    final xs = Float64List(width);
    for (var x = 0; x < width; x++) {
      xs[x] = artShows((x + 0.5) / width);
    }
    var i = 0;
    for (var y = 0; y < height; y++) {
      final fy = (y + 0.5) / height;
      final b = bottom(fy);
      for (var x = 0; x < width; x++) {
        final a = xs[x] * b * topShade(fy) * 255 + noise(x, y) - 0.5;
        out[i + 3] = a <= 0 ? 0 : (a >= 255 ? 255 : a.round());
        i += 4;
      }
    }
    return out;
  }
}

/// Builds and keeps the masks, per kind and pixel size (a few: one per screen size in use).
class NgHeroMaskCache {
  NgHeroMaskCache._();

  static final NgHeroMaskCache instance = NgHeroMaskCache._();

  final LinkedHashMap<String, Future<ui.Image>> _entries = LinkedHashMap();

  /// Test hook: build masks on the calling isolate (widget tests cannot wait on another isolate).
  @visibleForTesting
  static bool debugSynchronous = false;

  Future<ui.Image> get(NgHeroMaskKind kind, int width, int height) {
    final key = '${kind.name}/$width/$height';
    final hit = _entries.remove(key);
    if (hit != null) return _entries[key] = hit;
    final future = _build(kind, width, height);
    _entries[key] = future;
    while (_entries.length > 6) {
      _entries.remove(_entries.keys.first);
    }
    return future;
  }

  static Future<ui.Image> _build(NgHeroMaskKind kind, int width, int height) async {
    final bytes = debugSynchronous
        ? NgHeroMasks.pixels(kind, width, height)
        : await compute(_pixelsIn, (kind.index, width, height));
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(bytes, width, height, ui.PixelFormat.rgba8888, completer.complete);
    return completer.future;
  }

  static Uint8List _pixelsIn((int, int, int) args) =>
      NgHeroMasks.pixels(NgHeroMaskKind.values[args.$1], args.$2, args.$3);
}

/// Shows [child] through a dithered hero mask of [kind], built at half the screen's pixel density (each noise cell is
/// 2 x 2 device pixels; drawn unfiltered so the dither survives). Nothing shows until the mask is ready (a frame or
/// two, once per size).
class NgHeroMasked extends StatefulWidget {
  const NgHeroMasked({super.key, required this.kind, required this.child});

  final NgHeroMaskKind kind;
  final Widget child;

  @override
  State<NgHeroMasked> createState() => _NgHeroMaskedState();
}

class _NgHeroMaskedState extends State<NgHeroMasked> {
  ui.Image? _mask;
  String? _for;

  void _ensure(Size size, double ratio) {
    final scale = math.max(0.5, ratio / 2);
    final w = (size.width * scale).round().clamp(1, 4096);
    final h = (size.height * scale).round().clamp(1, 4096);
    final key = '${widget.kind.name}/$w/$h';
    if (key == _for) return;
    _for = key;
    NgHeroMaskCache.instance.get(widget.kind, w, h).then((image) {
      if (!mounted || _for != key) return;
      setState(() => _mask = image);
    });
  }

  @override
  Widget build(BuildContext context) {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        if (size.isFinite && !size.isEmpty) _ensure(size, ratio);
        final mask = _mask;
        if (mask == null) return const SizedBox.expand();
        return ShaderMask(
          blendMode: BlendMode.dstIn,
          shaderCallback: (rect) => ImageShader(
            mask,
            TileMode.clamp,
            TileMode.clamp,
            Matrix4.diagonal3Values(rect.width / mask.width, rect.height / mask.height, 1).storage,
            filterQuality: FilterQuality.none,
          ),
          child: widget.child,
        );
      },
    );
  }
}
