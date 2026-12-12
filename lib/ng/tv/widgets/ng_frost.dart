import 'dart:async';
import 'dart:collection';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../media/ids.dart';
import '../../../media/media_item.dart';
import '../../../utils/media_image_helper.dart';
import '../../../utils/provider_extensions.dart';

/// How a picture is pre-blurred (S2 "Surfaces"): never a live blur; each image is shrunk, blurred, toned and
/// masked once, cached, then drawn scaled up.
@immutable
class NgBlurRecipe {
  const NgBlurRecipe({
    required this.width,
    required this.sigma,
    this.saturation = 1,
    this.brightness = 1,
    this.maxLightness,
    this.frostMask = false,
  });

  /// The frost behind detail-page text: 240 px wide, sigma 12, saturation 1.2, brightness .45, masked.
  static const NgBlurRecipe frost = NgBlurRecipe(
    width: 240,
    sigma: 12,
    saturation: 1.2,
    brightness: 0.45,
    frostMask: true,
  );

  /// Collection and "search elsewhere" tiles: 67 px wide, sigma 5, brightness .42 or darker until the mean
  /// lightness is at most .15.
  static const NgBlurRecipe tile = NgBlurRecipe(width: 67, sigma: 5, brightness: 0.42, maxLightness: 0.15);

  final int width;
  final double sigma;
  final double saturation;
  final double brightness;

  /// Darken further until the image's mean lightness is at most this.
  final double? maxLightness;

  /// Bake the frost mask into alpha: opaque for x < 52%, gone by 72%; opaque below 62% y, gone above 40% y (the
  /// larger of the two).
  final bool frostMask;

  String get id => '$width/$sigma/$saturation/$brightness/$maxLightness/$frostMask';
}

/// Renders and caches pre-blurred pictures (at most [capacity], least recently used dropped).
class NgPreBlurCache {
  NgPreBlurCache._();

  static final NgPreBlurCache instance = NgPreBlurCache._();

  static const int capacity = 32;

  final LinkedHashMap<String, Future<ui.Image?>> _entries = LinkedHashMap();

  /// The pre-blurred picture of [provider] (decoded at the recipe's width), rendered once per [key] and recipe.
  Future<ui.Image?> get(String key, ImageProvider provider, NgBlurRecipe recipe) {
    final cacheKey = '${recipe.id}|$key';
    final hit = _entries.remove(cacheKey);
    if (hit != null) {
      _entries[cacheKey] = hit;
      return hit;
    }
    final future = _render(provider, recipe).catchError((Object _) => null);
    _entries[cacheKey] = future;
    while (_entries.length > capacity) {
      final oldest = _entries.keys.first;
      final evicted = _entries.remove(oldest);
      unawaited(evicted?.then((image) => image?.dispose()));
    }
    return future;
  }

  static Future<ui.Image> _decode(ImageProvider provider, int width) {
    final completer = Completer<ui.Image>();
    final stream = ResizeImage(provider, width: width, policy: ResizeImagePolicy.fit).resolve(ImageConfiguration.empty);
    late final ImageStreamListener listener;
    listener = ImageStreamListener(
      (info, _) {
        stream.removeListener(listener);
        completer.complete(info.image.clone());
        info.dispose();
      },
      onError: (error, stack) {
        stream.removeListener(listener);
        completer.completeError(error, stack);
      },
    );
    stream.addListener(listener);
    return completer.future;
  }

  static List<double> _toneMatrix(double saturation, double brightness) {
    const r = 0.2126, g = 0.7152, b = 0.0722;
    final s = saturation;
    final k = brightness;
    return [
      (r + (1 - r) * s) * k, (g - g * s) * k, (b - b * s) * k, 0, 0, //
      (r - r * s) * k, (g + (1 - g) * s) * k, (b - b * s) * k, 0, 0, //
      (r - r * s) * k, (g - g * s) * k, (b + (1 - b) * s) * k, 0, 0, //
      0, 0, 0, 1, 0,
    ];
  }

  static Future<ui.Image> _paint(ui.Image source, NgBlurRecipe recipe, double brightness) {
    final width = source.width;
    final height = source.height;
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    final rect = Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble());
    canvas.saveLayer(rect, Paint());
    canvas.drawImage(
      source,
      Offset.zero,
      Paint()
        ..filterQuality = FilterQuality.low
        ..imageFilter = ui.ImageFilter.blur(sigmaX: recipe.sigma, sigmaY: recipe.sigma, tileMode: TileMode.clamp)
        ..colorFilter = ColorFilter.matrix(_toneMatrix(recipe.saturation, brightness)),
    );
    if (recipe.frostMask) {
      // Alpha = the larger of the horizontal and vertical masks: draw each with "lighten" into a mask layer.
      canvas.saveLayer(rect, Paint()..blendMode = BlendMode.dstIn);
      canvas.drawRect(
        rect,
        Paint()
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(width.toDouble(), 0),
            const [Color(0xFF000000), Color(0xFF000000), Color(0x00000000)],
            const [0, 0.52, 0.72],
          ),
      );
      canvas.drawRect(
        rect,
        Paint()
          ..blendMode = BlendMode.lighten
          ..shader = ui.Gradient.linear(
            Offset.zero,
            Offset(0, height.toDouble()),
            const [Color(0x00000000), Color(0x00000000), Color(0xFF000000), Color(0xFF000000)],
            const [0, 0.40, 0.62, 1],
          ),
      );
      canvas.restore();
    }
    canvas.restore();
    return recorder.endRecording().toImage(width, height);
  }

  /// Mean lightness (0..1) of the top-right 70 x 21 dp patch of the art (S2 "Clock corner"), the patch measured on
  /// the art as drawn across the 1200-wide canvas: x 1090..1160 of 1200, y 20..41 of a [artHeight]-tall box.
  static Future<double> cornerLightness(ImageProvider provider, {double artHeight = 540}) async {
    final source = await _decode(provider, 240);
    try {
      final w = source.width, h = source.height;
      // The art is cover-fitted: the visible band is centred when the box is wider than the picture.
      final boxRatio = 1200 / artHeight;
      final srcRatio = w / h;
      final visibleH = srcRatio >= boxRatio ? h.toDouble() : w / boxRatio;
      final top = (h - visibleH) / 2;
      final x0 = (w * 1090 / 1200).floor(), x1 = (w * 1160 / 1200).ceil().clamp(x0 + 1, w);
      final y0 = (top + visibleH * 20 / artHeight).floor(),
          y1 = (top + visibleH * 41 / artHeight).ceil().clamp(y0 + 1, h);
      final data = await source.toByteData();
      if (data == null) return 0;
      var sum = 0.0;
      var count = 0;
      for (var y = y0; y < y1; y++) {
        for (var x = x0; x < x1; x++) {
          final i = (y * w + x) * 4;
          if (i + 2 >= data.lengthInBytes) continue;
          final r = data.getUint8(i), g = data.getUint8(i + 1), b = data.getUint8(i + 2);
          final hi = r > g ? (r > b ? r : b) : (g > b ? g : b);
          final lo = r < g ? (r < b ? r : b) : (g < b ? g : b);
          sum += (hi + lo) / 510;
          count++;
        }
      }
      return count == 0 ? 0 : sum / count;
    } finally {
      source.dispose();
    }
  }

  static Future<double> _meanLightness(ui.Image image) async {
    final data = await image.toByteData();
    if (data == null) return 0;
    var sum = 0.0;
    var count = 0;
    for (var i = 0; i + 3 < data.lengthInBytes; i += 4) {
      final r = data.getUint8(i), g = data.getUint8(i + 1), b = data.getUint8(i + 2);
      final max = [r, g, b].reduce((a, c) => a > c ? a : c);
      final min = [r, g, b].reduce((a, c) => a < c ? a : c);
      sum += (max + min) / 510;
      count++;
    }
    return count == 0 ? 0 : sum / count;
  }

  static Future<ui.Image?> _render(ImageProvider provider, NgBlurRecipe recipe) async {
    final source = await _decode(provider, recipe.width);
    try {
      var brightness = recipe.brightness;
      var image = await _paint(source, recipe, brightness);
      final limit = recipe.maxLightness;
      if (limit != null) {
        final lightness = await _meanLightness(image);
        if (lightness > limit) {
          brightness *= limit / lightness;
          image.dispose();
          image = await _paint(source, recipe, brightness);
        }
      }
      return image;
    } finally {
      source.dispose();
    }
  }
}

/// A pre-blurred picture drawn scaled up to fill its box ([BoxFit.cover]); nothing until it is ready.
class NgPreBlurredImage extends StatefulWidget {
  const NgPreBlurredImage({
    super.key,
    required this.cacheKey,
    required this.provider,
    required this.recipe,
    this.alignment = Alignment.center,
  });

  final String cacheKey;
  final ImageProvider provider;
  final NgBlurRecipe recipe;
  final Alignment alignment;

  @override
  State<NgPreBlurredImage> createState() => _NgPreBlurredImageState();
}

class _NgPreBlurredImageState extends State<NgPreBlurredImage> {
  Future<ui.Image?>? _future;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= NgPreBlurCache.instance.get(widget.cacheKey, widget.provider, widget.recipe);
  }

  @override
  void didUpdateWidget(NgPreBlurredImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cacheKey != widget.cacheKey || oldWidget.recipe.id != widget.recipe.id) {
      _future = NgPreBlurCache.instance.get(widget.cacheKey, widget.provider, widget.recipe);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<ui.Image?>(
    future: _future,
    builder: (context, snapshot) {
      final image = snapshot.data;
      if (image == null) return const SizedBox.shrink();
      return RawImage(image: image, fit: BoxFit.cover, alignment: widget.alignment, filterQuality: FilterQuality.low);
    },
  );
}

/// The darkened, pre-blurred background of a collection tile, from the item's own poster.
class NgTileFrost extends StatelessWidget {
  const NgTileFrost({super.key, required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context) {
    final path = item.posterThumb();
    if (path == null || path.isEmpty) return const SizedBox.shrink();
    final client = context.watchArtworkClient(serverIdOrNull(item.serverId));
    final url = MediaImageHelper.getOptimizedImageUrl(
      client: client,
      thumbPath: path,
      maxWidth: 160,
      maxHeight: 240,
      pixelRatio: 1,
    );
    if (url.isEmpty) return const SizedBox.shrink();
    return NgPreBlurredImage(
      cacheKey: url,
      provider: MediaImageHelper.serverArtworkProvider(imageUrl: url, memWidth: 160, memHeight: 240),
      recipe: NgBlurRecipe.tile,
    );
  }
}

/// The S2 clock-corner tone: a radial 340 x 150 patch of the page colour (.90 at the centre, .66 at 45%, 0 at the
/// edge) in the top-right corner, shown only while the art behind the clock is bright (patch lightness over .33).
/// [probe] measures the art once per key; the latest probe decides.
class NgClockTone extends StatelessWidget {
  const NgClockTone({super.key});

  static const double threshold = 0.24;
  static final ValueNotifier<double> lightness = ValueNotifier<double>(0);
  static final Map<String, double> _cache = {};
  static String? _latest;

  /// Publishes a corner lightness measured elsewhere (the accent's one small decode).
  static void publish(String key, double value) {
    _latest = key;
    _cache[key] = value;
    if (lightness.value != value) lightness.value = value;
  }

  /// Measures the art behind the clock for [key] (a cached answer is used at once) and publishes it.
  static void probe(String key, ImageProvider provider, {double artHeight = 540}) {
    _latest = key;
    final known = _cache[key];
    if (known != null) {
      if (lightness.value != known) Future.microtask(() => lightness.value = known);
      return;
    }
    if (_cache.containsKey('pending:$key')) return;
    _cache['pending:$key'] = 0;
    NgPreBlurCache.cornerLightness(provider, artHeight: artHeight)
        .then((value) {
          _cache[key] = value;
          if (_latest == key) lightness.value = value;
        })
        .catchError((Object _) {
          _cache.remove('pending:$key');
        });
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ValueListenableBuilder<double>(
        valueListenable: lightness,
        builder: (context, value, _) => AnimatedOpacity(
          duration: const Duration(milliseconds: 240),
          opacity: value > threshold ? 1 : 0,
          child: const SizedBox(width: 220, height: 90, child: CustomPaint(painter: _ClockTonepainter())),
        ),
      ),
    );
  }
}

class _ClockTonepainter extends CustomPainter {
  const _ClockTonepainter();

  @override
  void paint(Canvas canvas, Size size) {
    // A circle of radius 340 squashed to the 340 x 150 box, centred on the top-right corner.
    canvas.save();
    canvas.translate(size.width, 0);
    canvas.scale(1, size.height / size.width);
    final paint = Paint()
      ..shader = ui.Gradient.radial(
        Offset.zero,
        size.width,
        const [Color(0xE6050608), Color(0xA8050608), Color(0x00050608)],
        const [0, 0.45, 1],
      );
    canvas.drawCircle(Offset.zero, size.width, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _ClockTonepainter oldDelegate) => false;
}
