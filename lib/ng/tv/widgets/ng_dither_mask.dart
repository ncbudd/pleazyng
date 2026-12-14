import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// The hero's soft edges, as an alpha mask baked once into a bitmap with dithering, so a fade can never show bands (a
/// smooth gradient over a few 8-bit levels draws visible rings on a TV; 12-10 decision). S4: the mask carries the
/// three-layer scrim (top vignette, left editorial mask, bottom horizon dissolve) at the mockup's stops
/// ([NgHeroMasks.leftStops], [NgHeroMasks.bottomStops], [NgHeroMasks.topAlpha]); formerly the S2 look: a flat page on the left, the art dissolving into it, and the bottom dissolving into the page from
/// [NgHeroMasks.fadeFrom] of the height, so no edge of the picture is ever visible.
enum NgHeroMaskKind {
  /// The art, dissolved into the page on the left and at the bottom.
  sharp,
}

abstract final class NgHeroMasks {
  /// S4 (home-1080 mockup) scrim stops. Each layer is the canvas colour at an alpha along its axis, linear between
  /// the stops exactly as CSS gradients are; the art's alpha is what is left of them all (1 - left) (1 - bottom)
  /// (1 - top), which equals stacking the three scrims on the art. Baked here so the dither can break up every step.
  ///
  /// Left editorial mask, by fraction of the width: (position, scrim alpha).
  static const List<(double, double)> leftStops = [(0, 1), (0.26, 0.94), (0.48, 0.72), (0.70, 0.22), (0.86, 0)];

  /// Bottom horizon dissolve, by fraction of the height measured UP from the bottom edge.
  static const List<(double, double)> bottomStops = [(0, 1), (0.06, 1), (0.28, 0.92), (0.52, 0.45), (0.76, 0)];

  /// Top vignette: alpha .84 at the top edge, .42 at [topMid], gone at [topSpan] of the box (200 of the 1080 px stage).
  static const double topAlpha = 0.84;
  static const double topMid = 0.1600; // .42 at 115 px of the 1080 px stage
  static const double topSpan = 0.2783; // gone at 200 px

  static double _along(List<(double, double)> stops, double x) {
    if (x <= stops.first.$1) return stops.first.$2;
    for (var i = 1; i < stops.length; i++) {
      if (x <= stops[i].$1) {
        final (x0, a0) = stops[i - 1];
        final (x1, a1) = stops[i];
        return a0 + (a1 - a0) * (x - x0) / (x1 - x0);
      }
    }
    return stops.last.$2;
  }

  /// The left editorial scrim's alpha at [x] (0 to 1 across the box).
  static double leftScrim(double x) => _along(leftStops, x);

  /// The bottom horizon scrim's alpha at [y] (0 to 1 down the box).
  static double bottomScrim(double y) => _along(bottomStops, 1 - y);

  /// The top vignette's alpha at [y].
  static double topScrim(double y) {
    if (y >= topSpan) return 0;
    if (y <= topMid) return topAlpha + (0.42 - topAlpha) * (y / topMid);
    return 0.42 * (1 - (y - topMid) / (topSpan - topMid));
  }

  /// How much of the art shows through the left scrim at [x]: none at the left edge, all of it from 84%.
  static double artShows(double x) => 1 - leftScrim(x);

  /// What the bottom scrim leaves of the art at [y]: all of it above 30% up, none at the bottom edge.
  static double bottom(double y) => 1 - bottomScrim(y);

  /// What the top vignette leaves of the art at [y].
  static double topShade(double y) => 1 - topScrim(y);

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
        // Its own layer: the masked art is rastered once and reused while anything around it moves or fades.
        return RepaintBoundary(
          child: ShaderMask(
            blendMode: BlendMode.dstIn,
            shaderCallback: (rect) => ImageShader(
              mask,
              TileMode.clamp,
              TileMode.clamp,
              Matrix4.diagonal3Values(rect.width / mask.width, rect.height / mask.height, 1).storage,
              filterQuality: FilterQuality.none,
            ),
            child: widget.child,
          ),
        );
      },
    );
  }
}
