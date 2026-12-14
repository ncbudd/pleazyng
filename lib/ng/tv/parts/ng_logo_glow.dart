import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../theme/ng_perf.dart';

/// Whether the visible pixels of [image] average under 0.25 luminance (alpha-weighted). False when it cannot tell.
Future<bool> ngLogoIsDark(ui.Image image) async {
  try {
    final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
    if (data == null) return false;
    var weight = 0.0, sum = 0.0;
    for (var i = 0; i + 3 < data.lengthInBytes; i += 4) {
      final a = data.getUint8(i + 3) / 255;
      if (a < 0.125) continue;
      final luma = (0.2126 * data.getUint8(i) + 0.7152 * data.getUint8(i + 1) + 0.0722 * data.getUint8(i + 2)) / 255;
      sum += luma * a;
      weight += a;
    }
    return weight > 20 && sum / weight < 0.25;
  } catch (_) {
    return false;
  }
}

/// The lift behind a dark title logo (G12): a soft white silhouette of the logo itself, blurred wide and tight, so a
/// mostly dark logo stays readable on a dark backdrop. A light logo ([dark] false) is drawn as it is.
class NgLogoLift extends StatelessWidget {
  const NgLogoLift({super.key, required this.dark, required this.child});

  final bool dark;
  final Widget child;

  static const ColorFilter _white = ColorFilter.mode(Color(0xFFFFFFFF), BlendMode.srcIn);

  @override
  Widget build(BuildContext context) {
    // The reduced tier draws the logo plain (two live blurs per dark logo are not worth it on a weak GPU).
    if (!dark || NgPerf.reduced) return child;
    // The two glows are blurred in their own layers (rastered once while the logo sits still).
    return Stack(
      clipBehavior: Clip.none,
      children: [
        RepaintBoundary(
          child: ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12, tileMode: TileMode.decal),
            child: Opacity(
              opacity: 0.6,
              child: ColorFiltered(colorFilter: _white, child: child),
            ),
          ),
        ),
        RepaintBoundary(
          child: ImageFiltered(
            imageFilter: ui.ImageFilter.blur(sigmaX: 3, sigmaY: 3, tileMode: TileMode.decal),
            child: Opacity(
              opacity: 0.45,
              child: ColorFiltered(colorFilter: _white, child: child),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// A title logo with the lift when its pixels are mostly dark: it reads the picture once (the logo is already in the
/// image cache), then draws [builder]'s logo with [NgLogoLift]. Until it knows, the logo shows plain.
class NgLogoGlow extends StatefulWidget {
  const NgLogoGlow({super.key, required this.provider, required this.builder});

  final ImageProvider provider;
  final WidgetBuilder builder;

  @override
  State<NgLogoGlow> createState() => _NgLogoGlowState();
}

class _NgLogoGlowState extends State<NgLogoGlow> {
  static final Map<ImageProvider, bool> _known = {};

  bool _dark = false;
  ImageStream? _stream;
  ImageStreamListener? _listener;

  @override
  void initState() {
    super.initState();
    _read();
  }

  @override
  void didUpdateWidget(NgLogoGlow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.provider != widget.provider) {
      _stop();
      _read();
    }
  }

  void _read() {
    final known = _known[widget.provider];
    if (known != null) {
      _dark = known;
      return;
    }
    _dark = false;
    final stream = widget.provider.resolve(ImageConfiguration.empty);
    final listener = ImageStreamListener((info, _) {
      final provider = widget.provider;
      unawaited(
        ngLogoIsDark(info.image).then((dark) {
          info.dispose();
          if (_known.length > 64) _known.clear();
          _known[provider] = dark;
          if (mounted && provider == widget.provider && dark != _dark) setState(() => _dark = dark);
        }),
      );
    }, onError: (_, _) {});
    stream.addListener(listener);
    _stream = stream;
    _listener = listener;
  }

  void _stop() {
    if (_stream != null && _listener != null) _stream!.removeListener(_listener!);
    _stream = null;
    _listener = null;
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NgLogoLift(dark: _dark, child: widget.builder(context));
}
