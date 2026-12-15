import 'dart:math' as math;

import 'package:flutter/widgets.dart';

abstract final class NgCanvas {
  static const Size size = Size(1200, 675);
}

/// TV embedders report anything from 960 to 3840 logical pixels across.
/// Keep the same amount of content at every density. On non-16:9 surfaces
/// extend the longer axis so the whole display remains usable without cropping.
class NgCanvasScale extends StatelessWidget {
  const NgCanvasScale({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final viewport = constraints.biggest;
      if (viewport.isEmpty || !viewport.isFinite) return const SizedBox.shrink();
      final scale = math.min(viewport.width / NgCanvas.size.width, viewport.height / NgCanvas.size.height);
      final logical = viewport / scale;
      final outer = MediaQuery.of(context);
      // FittedBox transforms painting, semantics and hit tests together, including
      // the far edge when the logical canvas is larger than the display.
      return SizedBox.fromSize(
        size: viewport,
        child: FittedBox(
          child: SizedBox.fromSize(
            size: logical,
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
