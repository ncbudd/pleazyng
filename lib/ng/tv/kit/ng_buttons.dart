import 'package:flutter/widgets.dart';

import '../focus/ng_focus_key.dart';
import '../theme/ng_obsidian.dart';
import '../theme/ng_tokens.dart';
import 'ng_capsule.dart';
import 'ng_glyph.dart';
import 'ng_kit_theme.dart';
import 'ng_pressable.dart';
import 'ng_tab_settle.dart';

/// Space between pills in a row (S3-SPEC §1 rule 7).
const double ngPillGap = 18;

/// A row of pills that starts 3 in from its edge so the focused ring lands on the safe line, [ngPillGap] apart.
/// Up/Down do nothing inside it when [blockVertical] (dialog pill rows).
class NgPillRow extends StatelessWidget {
  const NgPillRow({
    super.key,
    required this.children,
    this.gap = ngPillGap,
    this.inset = 3,
    this.blockVertical = false,
  });

  final List<Widget> children;
  final double gap;
  final double inset;
  final bool blockVertical;

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: EdgeInsets.only(left: inset),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < children.length; i++) ...[if (i > 0) SizedBox(width: gap), children[i]],
        ],
      ),
    );
    return FocusTraversalGroup(
      policy: OrderedTraversalPolicy(),
      child: blockVertical ? NgPillRowKeys(child: row) : row,
    );
  }
}

/// The action pill drawn for [state] (S3-KIT §2.1): 36 tall (30 when [small]), radius full, 16 padding, icon 16
/// with a 7 gap, label 14/18 600 (700 focused). Focused: tint over the rest fill, a 2.5 ring outside, a lift and
/// scale 1.05 growing from the leading edge. Pressed: deeper tint, ring, no lift, scale 1. Disabled: the disabled
/// fill and text. Chosen: the chosen fill (pass a sage "check" [icon] with [iconColor] for "Watched").
/// Destructive: coral label and icon; focused, a coral tint under the apricot ring.
class NgPillView extends StatelessWidget {
  const NgPillView({
    super.key,
    required this.label,
    this.state = NgPartState.rest,
    this.icon,
    this.iconColor,
    this.small = false,
    this.overArt = false,
    this.busy = false,
    this.growFromRight = false,
    this.height,
    this.underlay,
    this.trailingIcon,
    this.detail,
    this.detailMaxWidth,
    this.platinum = false,
    this.labelSize,
  });

  /// The label's size in dp where a page needs it larger than the kit's (Find your next).
  final double? labelSize;

  /// The primary capsule of a dialog: platinum #F5F7FA with #050608 text, the S4 ring and canvas gap when focused.
  final bool platinum;

  /// Caps the [detail] text's width; a longer value ends in an ellipsis (null: as long as it is).
  final double? detailMaxWidth;

  final String label;
  final NgPartState state;

  /// A quiet second text after the label on a detail-page glass pill (the tracks Play will use).
  final String? detail;

  /// A glyph name drawn after the label (the "down" mark of a pill that opens a picker).
  final String? trailingIcon;

  /// Detail pages: the rest fill laid over this colour (S2 "Detail-page underlay").
  final Color? underlay;

  /// A glyph name from the S3 icon set.
  final String? icon;
  final Color? iconColor;
  final bool small;
  final bool overArt;

  /// Shows a spinner in place of the icon (the busy control, §2.13); the pill keeps its size.
  final bool busy;

  /// In a right-aligned row the focused pill grows from its right edge.
  final bool growFromRight;

  /// Overrides the height (toast pills are 28).
  final double? height;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final s = state;
    final focusedLook = s.ringed && !s.disabled;
    final Color labelColor;
    final Color glyphColor;
    if (s.disabled && busy) {
      // A busy pill keeps its label readable: it says what is happening.
      labelColor = tokens.textSecondary;
      glyphColor = tokens.textSecondary;
    } else if (s.disabled) {
      labelColor = NgKit.disabledText;
      glyphColor = NgKit.disabledText;
    } else if (focusedLook) {
      labelColor = NgCapsule.ink;
      glyphColor = NgCapsule.ink;
    } else if (s.destructive) {
      labelColor = NgKit.error;
      glyphColor = NgKit.error;
    } else {
      labelColor = tokens.textPrimary;
      glyphColor = iconColor ?? tokens.textPrimary;
    }
    // S5: 34 tall (28 when small), 12.5 dp labels (20 px), 16 padding.
    final h = height ?? (small ? 28.0 : 34.0);
    final fontSize = labelSize ?? (small || (height != null && height! < 30) ? 11.5 : 12.5);
    final pad = small ? 12.0 : (height != null && height! < 30 ? 11.0 : 16.0);
    final focusedScale = s.focused && !s.pressed && !s.disabled;
    // Rest: white 8.5% over the underlay (chosen reads a touch brighter); disabled: the quiet disabled fill.
    Color? rest;
    if (s.disabled) {
      rest = NgKit.disabledFill;
    } else if (s.chosen) {
      rest = const Color(0x24FFFFFF);
    }
    if (underlay != null && rest == null) rest = Color.alphaBlend(NgCapsule.restFill, underlay!);
    return AnimatedScale(
      scale: focusedScale ? tokens.focus.buttonScale : 1,
      alignment: growFromRight ? Alignment.centerRight : Alignment.centerLeft,
      duration: tokens.focusMove,
      curve: NgKit.ease,
      child: NgCapsule(
        height: h,
        focused: focusedLook,
        color: rest,
        border: s.disabled ? NgKit.disabledLine : null,
        padding: EdgeInsets.symmetric(horizontal: pad),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (busy) ...[
              NgSpinnerMark(size: 15, color: tokens.accent),
              const SizedBox(width: 7),
            ] else if (icon != null) ...[
              NgGlyph(icon!, size: 15, color: glyphColor),
              const SizedBox(width: 7),
            ],
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: NgKit.text(fontSize, 18, labelColor, weight: FontWeight.w600),
              ),
            ),
            if (detail != null) ...[
              const SizedBox(width: 8),
              // A long value ("English · Spanish · Off") ends in an ellipsis inside the pill's own padding, never at
              // its edge; the pill's width is capped by the caller (NgAudioSubsPill).
              ConstrainedBox(
                constraints: BoxConstraints(maxWidth: detailMaxWidth ?? double.infinity),
                child: Text(
                  detail!,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: NgKit.text(
                    fontSize * 0.8,
                    18,
                    focusedLook ? const Color(0xFF475569) : tokens.textTertiary,
                    weight: FontWeight.w500,
                  ),
                ),
              ),
              const SizedBox(width: 4),
            ],
            if (trailingIcon != null) ...[
              const SizedBox(width: 6),
              NgGlyph(trailingIcon!, size: 15, color: glyphColor),
            ],
          ],
        ),
      ),
    );
  }
}

/// A static spinner mark for busy controls: a 28% apricot arc on a .18 track. The animated spinner is
/// `NgSpinner`; this one is used inside controls that keep their size.
class NgSpinnerMark extends StatelessWidget {
  const NgSpinnerMark({super.key, required this.size, this.color, this.turn = 0});

  final double size;
  final Color? color;

  /// The arc's rotation in turns.
  final double turn;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: CustomPaint(
      painter: NgArcPainter(color: color ?? NgTokens.of(context).accent, turn: turn, stroke: size >= 28 ? 3 : 2.5),
    ),
  );
}

/// Paints the spinner: a [stroke] dp ring at .18 with a 28% arc in [color], starting [turn] turns from 40 degrees.
class NgArcPainter extends CustomPainter {
  NgArcPainter({required this.color, required this.turn, this.stroke = 3, this.opacity = 1});

  final Color color;
  final double turn;
  final double stroke;
  final double opacity;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final inner = rect.deflate(stroke / 2);
    canvas.drawOval(
      inner,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = const Color(0x2EF5F7FA),
    );
    const start = -1.5707963 + 0.6981317; // CSS conic "from 40deg" starts at 12 o'clock + 40 degrees
    canvas.drawArc(
      inner,
      start + turn * 6.2831853,
      0.28 * 6.2831853,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..color = color.withValues(alpha: color.a * opacity),
    );
  }

  @override
  bool shouldRepaint(NgArcPainter old) =>
      old.color != color || old.turn != turn || old.stroke != stroke || old.opacity != opacity;
}

/// A focusable action pill.
class NgPill extends StatelessWidget {
  const NgPill({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.iconColor,
    this.focusKey,
    this.focusNode,
    this.autofocus = false,
    this.enabled = true,
    this.chosen = false,
    this.destructive = false,
    this.small = false,
    this.overArt = false,
    this.busy = false,
    this.growFromRight = false,
    this.onLongPress,
    this.underlay,
    this.onFocusChange,
    this.trailingIcon,
    this.height,
    this.labelSize,
    this.detail,
    this.detailMaxWidth,
    this.platinum = false,
  });

  /// See [NgPillView.platinum].
  final bool platinum;

  /// See [NgPillView.detailMaxWidth].
  final double? detailMaxWidth;

  /// See [NgPillView.detail].
  final String? detail;

  /// Overrides the pill's height (the detail pages' second row is 34).
  final double? height;
  final double? labelSize;
  final String? trailingIcon;
  final Color? underlay;
  final ValueChanged<bool>? onFocusChange;
  final String label;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final String? icon;
  final Color? iconColor;
  final NgFocusKey? focusKey;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool enabled;
  final bool chosen;
  final bool destructive;
  final bool small;
  final bool overArt;

  /// While busy the pill is not focusable and shows a spinner.
  final bool busy;
  final bool growFromRight;

  @override
  Widget build(BuildContext context) => NgPressable(
    focusKey: focusKey,
    focusNode: focusNode,
    autofocus: autofocus,
    enabled: enabled && !busy,
    chosen: chosen,
    destructive: destructive,
    onPressed: onPressed,
    onLongPress: onLongPress,
    onFocusChange: onFocusChange,
    semanticLabel: label,
    builder: (context, state) => NgPillView(
      label: label,
      icon: icon,
      iconColor: iconColor,
      state: busy ? state.copyWith(disabled: false) : state,
      small: small,
      overArt: overArt,
      busy: busy,
      growFromRight: growFromRight,
      underlay: underlay,
      trailingIcon: trailingIcon,
      height: height,
      labelSize: labelSize,
      detail: detail,
      detailMaxWidth: detailMaxWidth,
      platinum: platinum,
    ),
  );
}

/// The icon button drawn for [state] (S3-KIT §2.2): a [size] circle (36; transport 40, Play 48) with an 18 glyph.
/// Focused: ring outside, scale 1.08 and its [name] under it. Toggled [on]: chosen fill and a 4 dp apricot dot.
class NgIconButtonView extends StatelessWidget {
  const NgIconButtonView({
    super.key,
    required this.icon,
    required this.name,
    this.state = NgPartState.rest,
    this.on = false,
    this.size = 36,
    this.width,
    this.overArt = false,
    this.underlay,
  });

  /// The rest fill is laid over this colour (the player's controls sit on dark glass so bright video cannot wash
  /// them out).
  final Color? underlay;

  final String icon;

  /// The accessible name (S5 draws no label under the button).
  final String name;
  final NgPartState state;
  final bool on;
  final double size;

  /// Wider than tall (the player's transport row); null = square.
  final double? width;
  final bool overArt;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final s = state;
    final focusedScale = s.focused && !s.pressed;
    final glyph = s.disabled
        ? NgKit.disabledText
        : s.focused
        ? NgCapsule.ink
        : tokens.textPrimary;
    // S5: a quiet rounded square (no circles, no ring, no label under it); focus alone turns it white.
    return AnimatedScale(
      scale: focusedScale ? NgObsidian.focusScale : 1,
      duration: tokens.focusMove,
      curve: NgKit.ease,
      child: SizedBox(
        width: width ?? size,
        height: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              child: NgCapsule(
                height: size,
                focused: s.focused && !s.disabled,
                color: on
                    ? tokens.chosenFill
                    : (underlay != null && !s.disabled ? Color.alphaBlend(NgCapsule.restFill, underlay!) : null),
                border: s.disabled ? NgKit.disabledLine : null,
                child: Center(
                  child: NgGlyph(icon, size: size >= 48 ? 22 : 18, color: glyph),
                ),
              ),
            ),
            if (on && !s.focused)
              Positioned(
                left: size / 2 - 2,
                bottom: 4,
                child: Container(
                  width: 4,
                  height: 4,
                  decoration: BoxDecoration(color: tokens.accent, shape: BoxShape.circle),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// A focusable icon button.
class NgIconButton extends StatelessWidget {
  const NgIconButton({
    super.key,
    required this.icon,
    required this.name,
    required this.onPressed,
    this.on = false,
    this.size = 36,
    this.width,
    this.focusKey,
    this.focusNode,
    this.enabled = true,
    this.overArt = false,
    this.autofocus = false,
    this.underlay,
  });

  final Color? underlay;
  final String icon;
  final String name;
  final VoidCallback? onPressed;
  final bool on;
  final double size;
  final double? width;
  final NgFocusKey? focusKey;
  final FocusNode? focusNode;
  final bool enabled;
  final bool overArt;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => NgPressable(
    focusKey: focusKey,
    focusNode: focusNode,
    enabled: enabled,
    autofocus: autofocus,
    onPressed: onPressed,
    semanticLabel: name,
    builder: (context, state) => NgIconButtonView(
      icon: icon,
      name: name,
      state: state,
      on: on,
      size: size,
      width: width,
      overArt: overArt,
      underlay: underlay,
    ),
  );
}

/// The play tile drawn for [state] (S3-KIT §2.3): 184 x 56, radius 16; play (or cube for 3D) glyph, line 1 16/700,
/// line 2 12/500 t2, an optional resume bar 3 tall inside.
class NgPlayTileView extends StatelessWidget {
  const NgPlayTileView({
    super.key,
    required this.title,
    required this.subtitle,
    this.state = NgPartState.rest,
    this.stereo3d = false,
    this.resume,
    this.width = 184,
    this.tag,
    this.underlay,
    this.growFromLeft = false,
    this.height = 56,
    this.subtitleLines = 1,
    this.focusScale,
    this.roomy = false,
    this.primary = false,
  });

  /// The detail page's main action: a platinum capsule with dark text (the others are glass).
  final bool primary;

  /// The focused scale in place of the theme's (a row of tiles caps it so a neighbour keeps its gap).
  final double? focusScale;

  /// Detail pages: a 22 play glyph with balanced room around the content (12 before the glyph box, whose mark
  /// starts 7 in; 5 to the text; 20 after it).
  final bool roomy;

  /// 56, or taller when line 2 wraps ([subtitleLines] 2): a long line 2 wraps before it is ever cut.
  final double height;
  final int subtitleLines;

  final String title;
  final String subtitle;
  final NgPartState state;
  final bool stereo3d;

  /// A small outlined tag after line 1 ("Remux", "WEB").
  final String? tag;

  /// Detail pages: the rest fill is laid over this colour (S2 "Detail-page underlay") so a tile on sharp art
  /// stays calm.
  final Color? underlay;

  /// The focused tile grows from its left edge (pill rows that start on the content edge).
  final bool growFromLeft;

  /// 0 to 1, or null for no bar.
  final double? resume;
  final double width;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final s = state;
    final fill = ngControlFill(s, tokens: tokens, rest: tokens.restFill);
    final focusedScale = s.focused && !s.pressed && !s.disabled;
    final glass = roomy && !s.focused && !s.disabled && tokens.focus.cardGap > 0;
    final glyph = s.disabled
        ? NgKit.disabledText
        : s.ringed
        ? tokens.accent
        : tokens.textPrimary;
    final line2 = s.disabled
        ? NgKit.disabledText
        : s.ringed
        ? tokens.textPrimary
        : tokens.textSecondary;
    if (!s.disabled) return _capsule(context, tokens, focusedScale);
    return AnimatedScale(
      scale: focusedScale ? (focusScale ?? tokens.focus.buttonScale) : 1,
      alignment: growFromLeft ? Alignment.centerLeft : Alignment.center,
      duration: tokens.focusMove,
      curve: NgKit.ease,
      child: Container(
        width: width,
        height: height,
        decoration: ShapeDecoration(
          // S4: the primary action is a glass pill, white 18% with a brighter 38% rim.
          color: glass
              ? Color.alphaBlend(const Color(0x2EFFFFFF), underlay ?? const Color(0x00000000))
              : (underlay == null ? fill : Color.alphaBlend(fill, underlay!)),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(glass ? height / 2 : 16),
            side: s.ringed
                ? BorderSide(color: tokens.accent, width: 2.5, strokeAlign: BorderSide.strokeAlignOutside)
                : glass
                ? const BorderSide(color: Color(0x61FFFFFF))
                : BorderSide(color: s.disabled ? NgKit.disabledLine : tokens.innerLine),
          ),
          shadows: focusedScale ? NgKit.lift : const [],
        ),
        child: Stack(
          children: [
            Positioned.fill(
              child: Padding(
                padding: roomy
                    ? const EdgeInsets.only(left: 12, right: 20)
                    : const EdgeInsets.only(left: 14, right: 10),
                child: Row(
                  children: [
                    NgGlyph(stereo3d ? 'cube' : 'play', size: roomy ? 22 : 16, color: glyph),
                    SizedBox(width: roomy ? 5 : 10),
                    Expanded(
                      child: Transform.translate(
                        offset: Offset(0, resume != null ? -3 : 0),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  title,
                                  maxLines: 1,
                                  softWrap: false,
                                  style: NgKit.text(
                                    16,
                                    20,
                                    s.disabled ? NgKit.disabledText : tokens.textPrimary,
                                    weight: FontWeight.w700,
                                  ),
                                ),
                                if (tag != null) ...[const SizedBox(width: 6), NgTag(tag!)],
                              ],
                            ),
                            Text(
                              subtitle,
                              maxLines: subtitleLines,
                              softWrap: subtitleLines > 1,
                              overflow: TextOverflow.ellipsis,
                              style: NgKit.text(12, 16, line2, weight: FontWeight.w500),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (resume != null) Positioned(left: 14, right: 14, bottom: 6, child: NgBar(fraction: resume!, height: 3)),
          ],
        ),
      ),
    );
  }

  /// The S5 tile: a quiet surface (white 8.5%, 1 px white-7% border, 10 px radius); focus alone turns it white with
  /// ink text. [primary] no longer changes the look: every option looks the same at rest.
  Widget _capsule(BuildContext context, NgTokens tokens, bool focusedScale) {
    final s = state;
    final on = s.ringed;
    final titleColor = on ? NgCapsule.ink : tokens.textPrimary;
    final subColor = on ? const Color(0xFF475569) : tokens.textSecondary;
    final inner = ClipRRect(
      borderRadius: BorderRadius.circular(NgCapsule.restRadius),
      child: Stack(
        children: [
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.only(left: 14, right: 18),
              child: Row(
                children: [
                  NgGlyph(stereo3d ? 'cube' : 'play', size: 17, color: titleColor),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      mainAxisAlignment: MainAxisAlignment.center,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                title,
                                maxLines: 1,
                                softWrap: false,
                                overflow: TextOverflow.ellipsis,
                                style: NgKit.text(12.5, 16, titleColor, weight: FontWeight.w600),
                              ),
                            ),
                            if (tag != null) ...[const SizedBox(width: 6), NgTag(tag!)],
                          ],
                        ),
                        Text(
                          subtitle,
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                          style: NgKit.text(9.5, 12, subColor, weight: FontWeight.w500),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (resume != null) Positioned(left: 0, right: 0, bottom: 0, child: NgBar(fraction: resume!, height: 2.5)),
        ],
      ),
    );
    return AnimatedScale(
      scale: focusedScale ? (focusScale ?? tokens.focus.buttonScale) : 1,
      alignment: growFromLeft ? Alignment.centerLeft : Alignment.center,
      duration: tokens.focusMove,
      curve: NgKit.ease,
      child: NgCapsule(
        width: width,
        height: height,
        focused: on,
        color: underlay == null ? null : Color.alphaBlend(NgCapsule.restFill, underlay!),
        child: inner,
      ),
    );
  }
}

/// A plain bar: [fraction] in apricot over a .20 track (S3-KIT §2.13).
class NgBar extends StatelessWidget {
  const NgBar({super.key, required this.fraction, this.height = 4, this.start = 0});

  final double fraction;
  final double height;

  /// Where the filled part starts (the travelling bar of unknown length).
  final double start;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return SizedBox(
      height: height,
      child: LayoutBuilder(
        builder: (context, c) => Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: const Color(0x33F5F7FA),
                  borderRadius: BorderRadius.circular(height / 2 + 0.5),
                ),
              ),
            ),
            Positioned(
              left: c.maxWidth * start.clamp(0.0, 1.0),
              top: 0,
              bottom: 0,
              width: c.maxWidth * fraction.clamp(0.0, 1.0 - start.clamp(0.0, 1.0)),
              child: DecoratedBox(
                decoration: BoxDecoration(color: tokens.accent, borderRadius: BorderRadius.circular(height / 2 + 0.5)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A focusable play tile.
class NgPlayTile extends StatelessWidget {
  const NgPlayTile({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onPressed,
    this.stereo3d = false,
    this.resume,
    this.focusKey,
    this.focusNode,
    this.autofocus = false,
    this.enabled = true,
    this.onLongPress,
    this.tag,
    this.underlay,
    this.growFromLeft = false,
    this.onFocusChange,
    this.width = 184,
    this.height = 56,
    this.subtitleLines = 1,
    this.focusScale,
    this.roomy = false,
    this.primary = false,
  });

  final bool primary;
  final String? tag;
  final Color? underlay;
  final bool growFromLeft;
  final ValueChanged<bool>? onFocusChange;
  final double width;

  /// See [NgPlayTileView.focusScale] and [NgPlayTileView.roomy].
  final double? focusScale;
  final bool roomy;

  /// See [NgPlayTileView.height] and [NgPlayTileView.subtitleLines].
  final double height;
  final int subtitleLines;

  final String title;
  final String subtitle;
  final VoidCallback? onPressed;
  final VoidCallback? onLongPress;
  final bool stereo3d;
  final double? resume;
  final NgFocusKey? focusKey;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool enabled;

  @override
  Widget build(BuildContext context) => NgPressable(
    focusKey: focusKey,
    focusNode: focusNode,
    autofocus: autofocus,
    enabled: enabled,
    onPressed: onPressed,
    onLongPress: onLongPress,
    onFocusChange: onFocusChange,
    semanticLabel: '$title, $subtitle',
    builder: (context, state) => NgPlayTileView(
      title: title,
      subtitle: subtitle,
      state: state,
      stereo3d: stereo3d,
      resume: resume,
      tag: tag,
      underlay: underlay,
      growFromLeft: growFromLeft,
      width: width,
      height: height,
      subtitleLines: subtitleLines,
      focusScale: focusScale,
      roomy: roomy,
      primary: primary,
    ),
  );
}

/// A tab (S5): a quiet text tab, #8892A2 at rest, white 600 with a 1.6 dp underline when chosen; focused, it turns
/// white (#F5F7FA) with ink text at scale 1.03. [large]: the season tabs' size (19 px labels, 15 px counts).
class NgTabView extends StatelessWidget {
  const NgTabView({
    super.key,
    required this.label,
    this.focused = false,
    this.chosen = false,
    this.count,
    this.large = false,
  });

  final String label;
  final bool focused;
  final bool chosen;
  final String? count;
  final bool large;

  @override
  Widget build(BuildContext context) {
    final color = focused
        ? NgCapsule.ink
        : chosen
        ? const Color(0xFFFFFFFF)
        : const Color(0xFF8892A2);
    final countColor = focused ? const Color(0xFF4B5563) : const Color(0x5CFFFFFF);
    final weight = focused || chosen ? FontWeight.w600 : FontWeight.w500;
    final size = large ? 12.0 : 12.5; // mockup: top tabs 20 px (12.5 dp), season tabs 19 px
    return AnimatedScale(
      scale: focused ? 1.03 : 1,
      duration: NgTokens.tv.focusMove,
      curve: NgKit.ease,
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 7.5),
        decoration: BoxDecoration(color: focused ? NgCapsule.focusFill : null, borderRadius: BorderRadius.circular(5)),
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(label, maxLines: 1, softWrap: false, style: NgKit.text(size, 16, color, weight: weight)),
                if (count != null) ...[
                  const SizedBox(width: 5),
                  Text(count!, style: NgKit.text(size - 2.5, 16, countColor, weight: FontWeight.w500, tabular: true)),
                ],
              ],
            ),
            if (chosen && !focused)
              Positioned(
                left: 0,
                right: 0,
                bottom: -2,
                child: Container(
                  height: 1.6,
                  decoration: BoxDecoration(color: const Color(0xFFF5F7FA), borderRadius: BorderRadius.circular(1)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// A focusable tab: the page follows focus after [settle] ([ngTabSettle], 250 ms) without OK.
class NgTab extends StatefulWidget {
  const NgTab({
    super.key,
    required this.label,
    required this.chosen,
    required this.onSelected,
    this.count,
    this.focusKey,
    this.focusNode,
    this.onOpen,
    this.settle = ngTabSettle,
    this.glass = false,
  });

  /// S4 glass segment (the season tabs): chosen = a lit glass pill, focused = the ring with its canvas gap.
  final bool glass;
  final String label;
  final bool chosen;
  final VoidCallback onSelected;

  /// OK: the tab is chosen and then opened (a season tab opens the season page). Null: OK only chooses.
  final VoidCallback? onOpen;
  final String? count;
  final NgFocusKey? focusKey;
  final FocusNode? focusNode;
  final Duration settle;

  @override
  State<NgTab> createState() => _NgTabState();
}

class _NgTabState extends State<NgTab> {
  int _generation = 0;

  void _focusChanged(bool focused) {
    final gen = ++_generation;
    if (!focused || widget.chosen) return;
    Future.delayed(widget.settle, () {
      if (mounted && gen == _generation && !widget.chosen) widget.onSelected();
    });
  }

  @override
  Widget build(BuildContext context) => NgPressable(
    focusKey: widget.focusKey,
    focusNode: widget.focusNode,
    onPressed: () {
      widget.onSelected();
      widget.onOpen?.call();
    },
    onFocusChange: _focusChanged,
    chosen: widget.chosen,
    semanticLabel: widget.label,
    builder: (context, state) => widget.glass
        ? NgGlassTabView(label: widget.label, focused: state.ringed, chosen: widget.chosen, count: widget.count)
        : NgTabView(label: widget.label, focused: state.ringed, chosen: widget.chosen, count: widget.count),
  );
}

/// A season tab (S5): the same quiet underline text tab as [NgTabView], a little larger, count after it.
class NgGlassTabView extends StatelessWidget {
  const NgGlassTabView({super.key, required this.label, this.focused = false, this.chosen = false, this.count});

  final String label;
  final bool focused;
  final bool chosen;
  final String? count;

  static const double height = 30;

  @override
  Widget build(BuildContext context) =>
      NgTabView(label: label, focused: focused, chosen: chosen, count: count, large: true);
}

/// The segmented choice drawn for its state (S3-KIT §2.4): a 32 tall field-fill track with 2 padding, segments 28
/// tall, radius 14, 14 padding, 13/500 t2; the chosen segment has the chosen fill and t1 600; [focusedIndex] gets
/// the ring. [disabled] draws the whole control at .45.
class NgSegmentedView extends StatelessWidget {
  const NgSegmentedView({
    super.key,
    required this.options,
    required this.chosen,
    this.focusedIndex,
    this.disabled = false,
  });

  final List<String> options;
  final int chosen;
  final int? focusedIndex;
  final bool disabled;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final track = NgBox(
      height: 32,
      padding: const EdgeInsets.all(2),
      decoration: ShapeDecoration(
        color: const Color(0x66050608),
        shape: StadiumBorder(side: BorderSide(color: tokens.innerLine)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0) const SizedBox(width: 2),
            _segment(tokens, options[i], chosen: i == chosen, focused: i == focusedIndex),
          ],
        ],
      ),
    );
    return disabled ? Opacity(opacity: .45, child: track) : track;
  }

  Widget _segment(NgTokens tokens, String label, {required bool chosen, required bool focused}) {
    final fill = focused
        ? Color.alphaBlend(tokens.focus.fill, chosen ? tokens.chosenFill : tokens.restFill)
        : chosen
        ? tokens.chosenFill
        : null;
    return NgBox(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      alignment: Alignment.center,
      decoration: ShapeDecoration(
        color: fill,
        shape: StadiumBorder(
          side: focused
              ? BorderSide(color: tokens.accent, width: 2.5, strokeAlign: BorderSide.strokeAlignOutside)
              : BorderSide.none,
        ),
        shadows: focused ? NgKit.lift : const [],
      ),
      child: Text(
        label,
        maxLines: 1,
        softWrap: false,
        style: NgKit.text(
          13,
          16,
          focused || chosen ? tokens.textPrimary : tokens.textSecondary,
          weight: focused
              ? FontWeight.w700
              : chosen
              ? FontWeight.w600
              : FontWeight.w500,
        ),
      ),
    );
  }
}

/// A filter chip drawn for [state] (S3-KIT §2.5): 28 tall, radius 14, 12 padding, 13/600 t2. Chosen: chosen fill,
/// t1 and an apricot check. Focused: ring outside, no scale. [removable] adds an x after the label.
class NgChipView extends StatelessWidget {
  const NgChipView({super.key, required this.label, this.state = NgPartState.rest, this.icon, this.removable = false});

  final String label;
  final NgPartState state;
  final String? icon;
  final bool removable;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final s = state;
    final fill = ngControlFill(s, tokens: tokens, rest: tokens.restFill);
    final text = s.disabled
        ? NgKit.disabledText
        : s.ringed || s.chosen
        ? tokens.textPrimary
        : tokens.textSecondary;
    final glyphName = icon ?? (s.chosen ? 'check' : null);
    final glyphColor = s.chosen && icon == null ? tokens.accent : text;
    return NgBox(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: ShapeDecoration(
        color: fill,
        shape: StadiumBorder(
          side: s.ringed
              ? BorderSide(color: tokens.accent, width: 2.5, strokeAlign: BorderSide.strokeAlignOutside)
              : BorderSide(color: s.disabled ? NgKit.disabledLine : tokens.innerLine),
        ),
        shadows: s.focused && !s.pressed ? NgKit.lift : const [],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (glyphName != null) ...[NgGlyph(glyphName, size: 14, color: glyphColor), const SizedBox(width: 6)],
          Text(
            label,
            maxLines: 1,
            softWrap: false,
            style: NgKit.text(13, 16, text, weight: s.ringed ? FontWeight.w700 : FontWeight.w600),
          ),
          if (removable) ...[const SizedBox(width: 6), NgGlyph('x', size: 14, color: text)],
        ],
      ),
    );
  }
}

/// A focusable filter chip; OK toggles (or removes, when [removable]).
class NgChip extends StatelessWidget {
  const NgChip({
    super.key,
    required this.label,
    required this.onPressed,
    this.chosen = false,
    this.removable = false,
    this.icon,
    this.focusKey,
    this.focusNode,
    this.enabled = true,
    this.autofocus = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool chosen;
  final bool removable;
  final String? icon;
  final NgFocusKey? focusKey;
  final FocusNode? focusNode;
  final bool enabled;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => NgPressable(
    focusKey: focusKey,
    focusNode: focusNode,
    enabled: enabled,
    autofocus: autofocus,
    chosen: chosen,
    onPressed: onPressed,
    semanticLabel: label,
    builder: (context, state) => NgChipView(label: label, state: state, icon: icon, removable: removable),
  );
}

/// A title fact (S2 tag): 17 tall outline at .38, radius 5, 11/700. Never focusable.
class NgTag extends StatelessWidget {
  const NgTag(this.label, {super.key, this.color});

  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final c = color ?? tokens.textPrimary;
    return NgBox(
      height: 17,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: ShapeDecoration(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(5),
          side: const BorderSide(color: Color(0x61F5F7FA)),
        ),
      ),
      child: Center(
        widthFactor: 1,
        child: Text(label, style: NgKit.text(11, 17, c, weight: FontWeight.w700)),
      ),
    );
  }
}

/// A status badge (S3-KIT §2.5): an 18 tall dark chip, 11/700, with an optional 6 dp coral dot ("LIVE", "REC").
class NgStatusBadge extends StatelessWidget {
  const NgStatusBadge(this.label, {super.key, this.dot = false, this.dotColor});

  final String label;
  final bool dot;
  final Color? dotColor;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return NgBox(
      height: 18,
      padding: const EdgeInsets.symmetric(horizontal: 7),
      decoration: ShapeDecoration(
        color: const Color(0xD1050608),
        shape: const StadiumBorder(side: BorderSide(color: Color(0x38F5F7FA))),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: dotColor ?? NgKit.error, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
          ],
          Text(label, style: NgKit.text(11, 18, tokens.textPrimary, weight: FontWeight.w700)),
        ],
      ),
    );
  }
}

// ignore: unused-code
/// A count badge (S3-KIT §2.5): an 18 tall apricot capsule with ink 11/700 tabular figures.
class NgCountBadge extends StatelessWidget {
  const NgCountBadge(this.count, {super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return Container(
      constraints: const BoxConstraints(minWidth: 18),
      height: 18,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      decoration: ShapeDecoration(color: tokens.accent, shape: const StadiumBorder()),
      alignment: Alignment.center,
      child: Text('$count', style: NgKit.text(11, 18, tokens.accentInk, weight: FontWeight.w700, tabular: true)),
    );
  }
}
