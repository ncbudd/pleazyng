import '../../../utils/platform_detector.dart';
import 'package:flutter/widgets.dart';

import '../theme/ng_tokens.dart';
import 'ng_buttons.dart';
import 'ng_glyph.dart';
import 'ng_kit_theme.dart';

/// What a state block reports; it sets the glyph colour (S3-KIT §2.14).
enum NgStateKind {
  /// Neutral t2.
  empty,

  /// Coral.
  error,

  /// Amber.
  offline,
}

/// The empty, error or offline block (S3-KIT §2.14), left-aligned at the content edge: a 48 circle (rest fill)
/// with a 24 glyph, the title 20/26 700 14 below, one sentence 14/20 (up to 3 lines of [width]) 6 below, and up to
/// two pills (three on a full page) 18 below. [compact] is the form inside a row or panel: 36 circle, 16/20 title,
/// 13/18 text. Pass focusable [NgPill]s as [actions]; the first takes focus when the block replaces focused
/// content.
class NgStateBlock extends StatelessWidget {
  const NgStateBlock({
    super.key,
    required this.icon,
    required this.title,
    this.body,
    this.kind = NgStateKind.empty,
    this.actions = const [],
    this.compact = false,
    this.width = 420,
    this.circle,
    this.footer,
  });

  final String icon;
  final String title;
  final String? body;
  final NgStateKind kind;
  final List<Widget> actions;
  final bool compact;
  final double width;

  /// Overrides the circle size (some boards use 44).
  final double? circle;

  /// Anything under the pills (a retry countdown).
  final Widget? footer;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final color = switch (kind) {
      NgStateKind.empty => tokens.textSecondary,
      NgStateKind.error => NgKit.error,
      NgStateKind.offline => NgKit.warning,
    };
    final c = circle ?? (compact ? 36.0 : 48.0);
    return SizedBox(
      width: width + 20,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: c,
            height: c,
            decoration: ShapeDecoration(
              color: tokens.restFill,
              shape: CircleBorder(side: BorderSide(color: tokens.innerLine)),
            ),
            alignment: Alignment.center,
            child: NgGlyph(icon, size: 24, color: color),
          ),
          SizedBox(height: compact ? 8 : 14),
          Text(
            title,
            style: compact
                ? NgKit.text(16, 20, tokens.textPrimary, weight: FontWeight.w700)
                : NgKit.text(20, 26, tokens.textPrimary, weight: FontWeight.w700),
          ),
          if (body != null) ...[
            SizedBox(height: compact ? 4 : 6),
            SizedBox(
              width: width,
              child: Text(
                body!,
                maxLines: 3,
                overflow: TextOverflow.ellipsis,
                style: compact ? NgKit.text(13, 18, tokens.textBody) : NgKit.text(14, 20, tokens.textBody),
              ),
            ),
          ],
          if (actions.isNotEmpty) ...[
            const SizedBox(height: 18),
            // Pills may run past the block's text width (the boards let them), without clipping.
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: PlatformDetector.isDesktopOS() ? null : const NeverScrollableScrollPhysics(),
              clipBehavior: Clip.none,
              child: NgPillRow(children: actions),
            ),
          ],
          ?footer,
        ],
      ),
    );
  }
}

/// The in-row error bar (st-05, st-08): a 44 tall opaque chip with a glyph, a sentence and a small pill, 10
/// padding on the pill side.
class NgInlineErrorBar extends StatelessWidget {
  const NgInlineErrorBar({
    super.key,
    required this.text,
    required this.action,
    this.width = 420,
    this.icon = 'alert',
    this.iconColor = NgKit.error,
  });

  final String text;

  /// Usually a small [NgPill] (Try again).
  final Widget action;
  final double width;
  final String icon;
  final Color iconColor;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return NgBox(
      width: width,
      height: 44,
      padding: const EdgeInsets.only(left: 14, right: 10),
      decoration: ShapeDecoration(
        color: NgKit.opaqueChip,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: const BorderSide(color: NgKit.opaqueChipLine),
        ),
      ),
      child: Row(
        children: [
          NgGlyph(icon, size: 16, color: iconColor),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
              style: NgKit.text(13, 18, tokens.textBody, weight: FontWeight.w500),
            ),
          ),
          action,
        ],
      ),
    );
  }
}
