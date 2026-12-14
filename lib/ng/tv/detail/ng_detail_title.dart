import 'package:flutter/material.dart';

import '../../../media/media_item.dart';
import '../../../utils/media_image_helper.dart';
import '../../core/detail/ng_detail_prefs.dart';
import '../kit/ng_kit_theme.dart';
import '../parts/ng_art.dart';
import '../parts/ng_logo_glow.dart';

/// The title of a detail page: the clearlogo in its reserved [box] when the metadata says there is one, else the text
/// title. Never text first and then the logo (Nick 12-12): while the metadata is not in yet ([ready] false) and the
/// item names no logo, nothing is drawn, so the title that arrives is the final one; either fades in.
class NgDetailTitle extends StatelessWidget {
  const NgDetailTitle({
    super.key,
    required this.item,
    required this.ready,
    required this.text,
    required this.box,
    this.alignment = Alignment.bottomLeft,
  });

  final MediaItem item;

  /// The full metadata has been read (a card from a list may not list its logo).
  final bool ready;

  /// The text title (used when there is no logo, or the logo fails to load).
  final Widget text;
  final Size box;
  final Alignment alignment;

  static const Duration fade = Duration(milliseconds: 180);

  static Duration get _fade => NgKit.debugFreezeMotion ? Duration.zero : fade;

  @override
  Widget build(BuildContext context) {
    final logo = item.clearLogoPath;
    final wantsLogo = logo != null && logo.isNotEmpty && NgDetailPrefs.titleLogos();
    final provider = wantsLogo
        ? ngArtProvider(
            context,
            path: logo,
            serverId: item.serverId,
            width: box.width,
            height: box.height,
            type: ImageType.logo,
          )
        : null;
    if (provider == null) {
      if (!ready && !wantsLogo) return SizedBox(key: const ValueKey('ng-title-pending'), width: box.width, height: 0);
      return _FadeIn(key: const ValueKey('ng-title-text'), duration: _fade, child: text);
    }
    return ConstrainedBox(
      key: const ValueKey('ng-title-logo'),
      constraints: BoxConstraints.loose(box),
      child: NgLogoGlow(
        provider: provider,
        builder: (_) => Image(
          image: provider,
          fit: BoxFit.contain,
          alignment: alignment,
          frameBuilder: (context, child, frame, sync) =>
              AnimatedOpacity(opacity: sync || frame != null ? 1 : 0, duration: _fade, child: child),
          errorBuilder: (_, _, _) => _FadeIn(duration: _fade, child: text),
        ),
      ),
    );
  }
}

/// Fades its child in when it first appears.
class _FadeIn extends StatelessWidget {
  const _FadeIn({super.key, required this.duration, required this.child});

  final Duration duration;
  final Widget child;

  @override
  Widget build(BuildContext context) => duration == Duration.zero
      ? child
      : TweenAnimationBuilder<double>(
          tween: Tween(begin: 0, end: 1),
          duration: duration,
          builder: (context, v, child) => Opacity(opacity: v, child: child),
          child: child,
        );
}
