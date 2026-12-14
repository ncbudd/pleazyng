import 'package:flutter/widgets.dart';

/// The TV UI's layout canvas: 1200 x 675 dp on a 16:9 screen (12-10 decision, "everything is too big"). The S2/S3
/// numbers keep their values; drawn on a canvas 1.25 times as large, everything renders at 0.8 of the S2 size and
/// the extra room becomes more content. Anything anchored to the right or bottom edge reads the canvas size
/// ([MediaQuery.sizeOf]), never a literal 960 or 540.
abstract final class NgCanvas {
  /// How much smaller than the S2 960 x 540 canvas everything renders.
  static const double scale = 0.8;

  /// The canvas on a 960 x 540 dp screen (the Shield, the emulator).
  static const Size size = Size(1200, 675);
}

/// Lays its child out on the [NgCanvas] and scales the result to the screen, as a transform (vector-crisp: text and
/// shapes are drawn at the screen's resolution, not scaled as a bitmap). The device pixel ratio seen below it is
/// scaled too, so images are still decoded at the size they are shown. Same recipe as the app's FormFactorScale.
class NgCanvasScale extends StatelessWidget {
  const NgCanvasScale({super.key, required this.child, this.scale = NgCanvas.scale});

  final Widget child;
  final double scale;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final outer = MediaQuery.of(context);
        final logical = Size(constraints.maxWidth / scale, constraints.maxHeight / scale);
        return Transform.scale(
          scale: scale,
          alignment: Alignment.topLeft,
          transformHitTests: true,
          // The canvas is larger than the screen (scale < 1), so it must overflow the incoming constraint: an Align
          // only loosens it, and the canvas would be clamped back to the screen size (the first emulator walk drew a
          // 960 x 540 layout shrunk into the top-left 80%).
          child: OverflowBox(
            alignment: Alignment.topLeft,
            minWidth: logical.width,
            maxWidth: logical.width,
            minHeight: logical.height,
            maxHeight: logical.height,
            child: SizedBox(
              width: logical.width,
              height: logical.height,
              child: MediaQuery(
                data: outer.copyWith(
                  size: logical,
                  devicePixelRatio: outer.devicePixelRatio * scale,
                  padding: outer.padding / scale,
                  viewPadding: outer.viewPadding / scale,
                  viewInsets: outer.viewInsets / scale,
                  systemGestureInsets: outer.systemGestureInsets / scale,
                ),
                child: child,
              ),
            ),
          ),
        );
      },
    );
  }
}
