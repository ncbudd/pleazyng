import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../utils/media_image_helper.dart';
import '../parts/ng_art.dart';
import '../theme/ng_tokens.dart';

/// The vertical tone of a detail page: where the page colour starts to come up over the art, and how strong it is
/// half-way and at the bottom.
enum NgDetailTone {
  /// S2 movie-*: 0 at 45 %, .96 at the bottom.
  movie,

  /// S2 show: 0 at 30 %, .74 at 50 %, .97 at the bottom (the episode row sits lower on the art).
  show,
}

/// The art path a detail page shows full-bleed: the best backdrop for the canvas shape, else the art.
String? ngDetailBackdropPath(MediaItem item, Size canvas) {
  final candidates = item.heroArtCandidates(containerAspectRatio: canvas.width / canvas.height);
  if (candidates.isNotEmpty) return candidates.first;
  final art = item.artPath;
  if (art != null && art.isNotEmpty) return art;
  // An episode's own still stands in for the backdrop it does not have.
  final still = item.kind == MediaKind.episode ? item.thumbPath : null;
  return still == null || still.isEmpty ? null : still;
}

/// The detail page's art layers (S2 movie-single): the backdrop full-bleed, cover, anchored top right; the frost
/// (the same picture pre-blurred, its mask baked in) over the left side; then wide, soft tone fades in the page
/// colour (dithered gradients) so the text column on the left sits on a dark, calm surface: horizontal .78 at the
/// left edge, .55 half-way, gone by 72 %; vertical per [tone]; a soft scrim under the clock.
class NgDetailBackdrop extends StatelessWidget {
  const NgDetailBackdrop({
    super.key,
    required this.item,
    required this.size,
    this.tone = NgDetailTone.movie,
    this.blurArt = false,
  });

  final MediaItem item;
  final Size size;
  final NgDetailTone tone;

  /// Hide spoilers: the art is the episode's own still, blurred past recognition.
  final bool blurArt;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final base = tokens.base;
    final path = ngDetailBackdropPath(item, size);
    Color a(double o) => base.withValues(alpha: o);
    final vertical = switch (tone) {
      // Movies: eased from y 200 to the full page tone by y 372, just under the Cast & crew header (368), so no
      // art glows behind the cast row on any canvas.
      NgDetailTone.movie => (
        stops: [
          0.0,
          for (final y in const [200.0, 250.0, 290.0, 325.0, 352.0, 372.0]) math.min(1.0, y / size.height),
        ],
        alphas: const [0.0, 0.0, 0.2, 0.5, 0.78, 0.94, 1.0],
      ),
      // R9 P7: a little less dim than the first board (the art reads at full brightness above the episode row).
      NgDetailTone.show => (stops: const [0.0, 0.34, 0.56, 0.78, 1.0], alphas: const [0.0, 0.0, 0.66, 0.88, 0.97]),
    };
    return IgnorePointer(
      child: SizedBox.fromSize(
        size: size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: base),
            if (path != null) ...[
              if (blurArt)
                ImageFiltered(
                  imageFilter: ui.ImageFilter.blur(sigmaX: 14, sigmaY: 14, tileMode: TileMode.clamp),
                  child: NgArt(
                    path: path,
                    serverId: item.serverId,
                    width: size.width,
                    height: size.height,
                    type: ImageType.art,
                    alignment: Alignment.topRight,
                    placeholder: false,
                  ),
                )
              else
                NgArt(
                  path: path,
                  serverId: item.serverId,
                  width: size.width,
                  height: size.height,
                  type: ImageType.art,
                  alignment: Alignment.topRight,
                  placeholder: false,
                ),
              NgFrostArt(path: path, serverId: item.serverId, size: size),
            ],
            // Horizontal: the text column's dark side. Eased in seven stops so the falloff shows no band.
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  colors: [a(.78), a(.70), a(.62), a(.55), a(.36), a(.14), a(0)],
                  stops: const [0, 0.17, 0.34, 0.5, 0.58, 0.66, 0.72],
                ),
              ),
            ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [for (final o in vertical.alphas) a(o)],
                  stops: vertical.stops,
                ),
              ),
            ),
            // The bottom horizon (S4): the canvas colour at 96% of the height, .88 at 76%, gone by 28%, eased, so the
            // art never hard-clips behind the episode cards and the cast row.
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [a(0), a(.10), a(.30), a(.56), a(.76), a(.88), a(1)],
                  stops: const [0.28, 0.38, 0.5, 0.62, 0.70, 0.76, 0.96],
                ),
              ),
            ),
            // Under the clock: 340 x 150 ellipse at the top-right corner.
            Align(
              alignment: Alignment.topRight,
              child: SizedBox(
                // R11 S2: wider and stronger, so the white clock holds on pale art (56 Days); eased in eight stops.
                width: 460,
                height: 200,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: RadialGradient(
                      center: Alignment.topRight,
                      radius: 1,
                      transform: const _Ellipse(),
                      colors: [a(.94), a(.88), a(.80), a(.66), a(.46), a(.26), a(.10), a(0)],
                      stops: const [0, 0.16, 0.32, 0.48, 0.62, 0.76, 0.9, 1],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Stretches a radial gradient across the box so it becomes an ellipse with the box's own aspect.
class _Ellipse extends GradientTransform {
  const _Ellipse();

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) {
    final shortest = math.min(bounds.width, bounds.height);
    final sx = bounds.width / shortest;
    final sy = bounds.height / shortest;
    final cx = bounds.right;
    final cy = bounds.top;
    return Matrix4.identity()
      ..translateByDouble(cx, cy, 0, 1)
      ..scaleByDouble(sx, sy, 1, 1)
      ..translateByDouble(-cx, -cy, 0, 1);
  }
}
