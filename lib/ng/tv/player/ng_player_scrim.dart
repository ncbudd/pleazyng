import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

import '../widgets/ng_dither_mask.dart';

/// A page-tone scrim that fades from [strength] at its outer edge to nothing, baked once into a bitmap with
/// dithering (Nick 12-10: no large-area gradients, a smooth gradient bands on a TV). Drawn unfiltered at half the
/// screen's pixel density so each noise cell is 2 x 2 device pixels and the dither survives. Nothing shows until the
/// bitmap is ready (a frame or two, once per size).
class NgFadeScrim extends StatefulWidget {
  const NgFadeScrim({super.key, required this.strength, required this.fromTop});

  /// The scrim's alpha at the outer edge (0 to 1).
  final double strength;

  /// True when the scrim sits at the top edge, false at the bottom edge.
  final bool fromTop;

  /// Test hook: build the bitmap on the calling isolate (widget tests cannot wait on another isolate).
  @visibleForTesting
  static bool debugSynchronous = false;

  /// The scrim tone (the player's page tone).
  static const int tone = 0x0C0B0A;

  /// Alpha (0 to 255, before dithering) at [y] (0 at the outer edge, 1 at the inner one).
  static double alphaAt(double strength, double y) {
    final t = y.clamp(0.0, 1.0);
    return strength * 255 * (1 - t * t * (3 - 2 * t));
  }

  /// RGBA pixels of a [width] x [height] scrim, outer edge on the first row.
  static Uint8List pixels(double strength, int width, int height) {
    final out = Uint8List(width * height * 4);
    var i = 0;
    for (var y = 0; y < height; y++) {
      final a = alphaAt(strength, (y + 0.5) / height);
      for (var x = 0; x < width; x++) {
        final v = a + NgHeroMasks.noise(x, y) - 0.5;
        final alpha = v <= 0 ? 0 : (v >= 255 ? 255 : v.round());
        // Premultiplied RGBA.
        out[i] = ((tone >> 16) & 0xFF) * alpha ~/ 255;
        out[i + 1] = ((tone >> 8) & 0xFF) * alpha ~/ 255;
        out[i + 2] = (tone & 0xFF) * alpha ~/ 255;
        out[i + 3] = alpha;
        i += 4;
      }
    }
    return out;
  }

  @override
  State<NgFadeScrim> createState() => _NgFadeScrimState();
}

class _ScrimCache {
  static final LinkedHashMap<String, Future<ui.Image>> _entries = LinkedHashMap();

  static Future<ui.Image> get(double strength, int width, int height) {
    final key = '${strength.toStringAsFixed(3)}/$width/$height';
    final hit = _entries.remove(key);
    if (hit != null) return _entries[key] = hit;
    final future = _build(strength, width, height);
    _entries[key] = future;
    while (_entries.length > 6) {
      _entries.remove(_entries.keys.first);
    }
    return future;
  }

  static Future<ui.Image> _build(double strength, int width, int height) async {
    final bytes = NgFadeScrim.debugSynchronous
        ? NgFadeScrim.pixels(strength, width, height)
        : await compute(_pixelsIn, (strength, width, height));
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(bytes, width, height, ui.PixelFormat.rgba8888, completer.complete);
    return completer.future;
  }

  static Uint8List _pixelsIn((double, int, int) a) => NgFadeScrim.pixels(a.$1, a.$2, a.$3);
}

class _NgFadeScrimState extends State<NgFadeScrim> {
  ui.Image? _image;
  String? _for;

  void _ensure(Size size, double ratio) {
    final scale = math.max(0.5, ratio / 2);
    final w = (size.width * scale).round().clamp(1, 4096);
    final h = (size.height * scale).round().clamp(1, 4096);
    final key = '${widget.strength}/$w/$h';
    if (key == _for) return;
    _for = key;
    _ScrimCache.get(widget.strength, w, h).then((image) {
      if (!mounted || _for != key) return;
      setState(() => _image = image);
    });
  }

  @override
  Widget build(BuildContext context) {
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return IgnorePointer(
      child: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          if (size.isFinite && !size.isEmpty) _ensure(size, ratio);
          final image = _image;
          if (image == null) return const SizedBox.expand();
          return CustomPaint(
            size: Size.infinite,
            painter: _ScrimPainter(image, widget.fromTop),
          );
        },
      ),
    );
  }
}

class _ScrimPainter extends CustomPainter {
  _ScrimPainter(this.image, this.fromTop);

  final ui.Image image;
  final bool fromTop;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    if (!fromTop) {
      // The bitmap's outer edge is its first row: flip so it sits at the bottom.
      canvas.translate(0, size.height);
      canvas.scale(1, -1);
    }
    canvas.drawImageRect(
      image,
      Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()),
      Offset.zero & size,
      Paint()..filterQuality = FilterQuality.none,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ScrimPainter old) => old.image != image || old.fromTop != fromTop;
}
