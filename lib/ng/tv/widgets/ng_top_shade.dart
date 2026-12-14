import 'package:flutter/widgets.dart';

import '../theme/ng_tokens.dart';

/// The shared top shade behind a page's header row (tabs, pills, clock) when art runs under it (R11 G3): the page
/// colour at [strength] on the top edge easing to nothing over [height] dp, in eight stops so it shows no band.
/// Place it above the art and below the header. It never takes pointer or focus.
class NgTopShade extends StatelessWidget {
  const NgTopShade({super.key, this.height = 72, this.strength = .75});

  final double height;
  final double strength;

  @override
  Widget build(BuildContext context) {
    final base = NgTokens.of(context).base;
    final fs = const [0.0, .14, .28, .42, .57, .72, .86, 1.0];
    return IgnorePointer(
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [for (final f in fs) base.withValues(alpha: strength * (1 - f * f * (3 - 2 * f)))],
              stops: fs,
            ),
          ),
        ),
      ),
    );
  }
}
