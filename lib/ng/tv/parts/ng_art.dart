import 'package:flutter/widgets.dart';

import '../../../media/ids.dart';
import '../../../media/media_item.dart';
import '../../../utils/media_image_helper.dart';
import '../../../utils/provider_extensions.dart';
import '../theme/ng_tokens.dart';
import '../widgets/ng_frost.dart';

/// Resolves an artwork path to a picture without the network (goldens and widget tests).
typedef NgArtResolver = ImageProvider? Function(String path);

/// Lets a subtree draw artwork from [resolve] instead of the server (tests feed the board images through it).
class NgArtScope extends InheritedWidget {
  const NgArtScope({super.key, required this.resolve, required super.child});

  final NgArtResolver resolve;

  static NgArtResolver? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NgArtScope>()?.resolve;

  @override
  bool updateShouldNotify(NgArtScope oldWidget) => oldWidget.resolve != resolve;
}

/// The picture for [path] on [serverId], decoded for a [width] x [height] dp box on this screen; null when there
/// is no path or no way to load it.
ImageProvider? ngArtProvider(
  BuildContext context, {
  required String? path,
  required String? serverId,
  required double width,
  required double height,
  ImageType type = ImageType.poster,
}) {
  if (path == null || path.isEmpty) return null;
  final override = NgArtScope.maybeOf(context);
  if (override != null) return override(path);
  final client = context.watchArtworkClient(serverIdOrNull(serverId));
  final ratio = MediaQuery.maybeDevicePixelRatioOf(context) ?? 2;
  final url = MediaImageHelper.getOptimizedImageUrl(
    client: client,
    thumbPath: path,
    maxWidth: width,
    maxHeight: height,
    pixelRatio: ratio,
    imageType: type,
  );
  if (url.isEmpty) return null;
  return MediaImageHelper.serverArtworkProvider(
    imageUrl: url,
    memWidth: (width * ratio).round(),
    memHeight: (height * ratio).round(),
  );
}

/// A piece of artwork filling its box ([fit]), on the placeholder colour while it loads or when it is missing.
class NgArt extends StatelessWidget {
  const NgArt({
    super.key,
    required this.path,
    required this.serverId,
    required this.width,
    required this.height,
    this.type = ImageType.poster,
    this.fit = BoxFit.cover,
    this.alignment = Alignment.center,
    this.radius = 0,
    this.placeholder = true,
    this.circle = false,
  });

  /// The poster, still or backdrop of [item].
  factory NgArt.poster(MediaItem item, {Key? key, required double width, required double height, double radius = 10}) =>
      NgArt(key: key, path: item.posterThumb(), serverId: item.serverId, width: width, height: height, radius: radius);

  final String? path;
  final String? serverId;
  final double width;
  final double height;
  final ImageType type;
  final BoxFit fit;
  final Alignment alignment;
  final double radius;
  final bool placeholder;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    final provider = ngArtProvider(context, path: path, serverId: serverId, width: width, height: height, type: type);
    final fill = placeholder ? NgTokens.of(context).placeholder : const Color(0x00000000);
    Widget child = SizedBox(
      width: width,
      height: height,
      child: provider == null
          ? ColoredBox(color: fill)
          : Image(
              image: provider,
              width: width,
              height: height,
              fit: fit,
              alignment: alignment,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
              frameBuilder: (context, child, frame, sync) => frame == null && !sync ? ColoredBox(color: fill) : child,
              errorBuilder: (context, error, stack) => ColoredBox(color: fill),
            ),
    );
    if (circle) {
      child = ClipOval(child: child);
    } else if (radius > 0) {
      child = ClipRRect(borderRadius: BorderRadius.circular(radius), child: child);
    }
    return child;
  }
}

/// [path] softly blurred (a live ImageFiltered re-blurs whenever anything above it repaints; this blurs once into a
/// small cached picture and draws it scaled up). [sigma] is the blur at the displayed [displayWidth]; the picture is
/// blurred at [pixels] wide, so its sigma is scaled by pixels / displayWidth.
class NgSoftArt extends StatelessWidget {
  const NgSoftArt({
    super.key,
    required this.path,
    required this.serverId,
    required this.sigma,
    this.displayWidth = 1200,
    this.pixels = 240,
    this.type = ImageType.art,
    this.alignment = Alignment.center,
    this.fetchWidth = 480.0,
    this.fetchHeight = 270.0,
  });

  final String? path;
  final String? serverId;
  final double sigma;
  final double displayWidth;
  final int pixels;
  final ImageType type;
  final Alignment alignment;
  final double fetchWidth;
  final double fetchHeight;

  @override
  Widget build(BuildContext context) {
    final provider = ngArtProvider(
      context,
      path: path,
      serverId: serverId,
      width: fetchWidth,
      height: fetchHeight,
      type: type,
    );
    if (provider == null || path == null) return const SizedBox.shrink();
    final scaled = sigma * pixels / displayWidth;
    return NgPreBlurredImage(
      cacheKey: 'soft:$serverId:$path:$sigma:$pixels',
      provider: provider,
      recipe: NgBlurRecipe(width: pixels, sigma: scaled < 0.5 ? 0.5 : scaled),
      alignment: alignment,
    );
  }
}

/// The detail-page frost (S2 "Frost"): [path] pre-blurred once with [NgBlurRecipe.frost] (mask baked in) and drawn
/// over the whole box.
class NgFrostArt extends StatelessWidget {
  const NgFrostArt({super.key, required this.path, required this.serverId, required this.size});

  final String? path;
  final String? serverId;
  final Size size;

  @override
  Widget build(BuildContext context) {
    final provider = ngArtProvider(
      context,
      path: path,
      serverId: serverId,
      width: 480,
      height: 270,
      type: ImageType.art,
    );
    if (provider == null || path == null) return const SizedBox.shrink();
    return NgPreBlurredImage(
      cacheKey: 'frost:$serverId:$path',
      provider: provider,
      recipe: NgBlurRecipe.frost,
      alignment: Alignment.topRight,
    );
  }
}
