import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../focus/dpad_navigator.dart';
import '../focus/ng_focus_key.dart';
import '../theme/ng_tokens.dart';
import 'ng_buttons.dart';
import 'ng_glyph.dart';
import 'ng_kit_theme.dart';
import 'ng_pressable.dart';

/// Rows sit 2 apart: 42 pitch for 40 rows, 58 for 54 rows (54 + 4 on boards that space two-line rows), 34 for
/// small rows.
const double ngRowGap = 2;

/// The one list row drawn for its state (S3-KIT §2.6): 40 tall (54 with a [caption] or [error]), radius 12, 12
/// padding, 10 gap; label 14/20 600 t1; caption 12/16 500 t3; a leading [icon] 16 in t3; the [end] on the right
/// (values 13/500 t2, glyphs 14 t3). [small] rows are 32 tall, radius 8, label 14/500 body (menus, pickers,
/// sheets).
///
/// Focused: the tint over the rest fill with the ring drawn inside, 700, no scale; the icon turns apricot and the
/// end and caption brighten. Pressed: the deeper tint. [current]: the current fill (the chosen row of a single
/// choice, with an apricot check as its end). Disabled: all text in the disabled colour, controls at .4, and when
/// focused a dim ring (apricot .45) with no tint. Destructive: coral label and icon; focused, a coral tint.
/// [adjusting]: the tint and a 1 dp apricot line at .45 (the ring is on the control).
class NgRowView extends StatelessWidget {
  const NgRowView({
    super.key,
    required this.label,
    this.state = NgPartState.rest,
    this.caption,
    this.error,
    this.icon,
    this.leading,
    this.end,
    this.small = false,
    this.current = false,
    this.currentFill = true,
    this.adjusting = false,
    this.width,
    this.height,
    this.labelStyle,
    this.warn = false,
  });

  final String label;
  final NgPartState state;
  final String? caption;

  /// Replaces the caption (and the value): coral with a 12 alert glyph.
  final String? error;
  final String? icon;

  /// Anything before the label in place of [icon] (thumbs, avatars).
  final Widget? leading;

  /// The right-hand end; build it with [NgRowEnd] so it follows the row's state.
  final Widget? end;
  final bool small;
  final bool current;

  /// Whether the current row carries the current fill when it is not focused. Track lists turn it off: a chosen
  /// row shows the check and bright text only, so it never reads as focused.
  final bool currentFill;
  final bool adjusting;
  final double? width;
  final double? height;
  final TextStyle? labelStyle;

  /// Something needs attention (a server that does not answer): the label in t3, an amber alert before the
  /// caption, the caption in t2.
  final bool warn;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final s = state;
    final twoLine = caption != null || error != null;
    final h = height ?? (small ? 32.0 : (twoLine ? 54.0 : 40.0));
    final radius = small ? 8.0 : 12.0;

    Color? fill;
    BorderSide side = BorderSide.none;
    var lifted = false;
    if (s.disabled) {
      if (s.focused) side = const BorderSide(color: NgKit.disabledRing, width: 2.5);
    } else if (adjusting) {
      fill = Color.alphaBlend(tokens.focus.fill, tokens.restFill);
      side = const BorderSide(color: Color(0x73F5F7FA));
    } else if (s.pressed) {
      fill = Color.alphaBlend(NgKit.pressedTint, tokens.restFill);
      side = BorderSide(color: tokens.accent, width: 2.5);
    } else if (s.focused) {
      fill = Color.alphaBlend(s.destructive ? NgKit.errorTint : tokens.focus.fill, tokens.restFill);
      side = BorderSide(color: tokens.accent, width: 2.5);
      lifted = true;
    } else if (current && currentFill) {
      fill = tokens.currentFill;
    }

    final hot = !s.disabled && (s.ringed || adjusting);
    final Color labelColor;
    if (s.disabled) {
      labelColor = NgKit.disabledText;
    } else if (s.destructive && !s.ringed) {
      labelColor = NgKit.error;
    } else if (small && !hot && !current) {
      labelColor = tokens.textBody;
    } else {
      labelColor = tokens.textPrimary;
    }
    final FontWeight weight;
    if (s.disabled) {
      weight = small ? FontWeight.w500 : FontWeight.w600;
    } else if (hot) {
      weight = FontWeight.w700;
    } else if (small) {
      weight = current ? FontWeight.w600 : FontWeight.w500;
    } else {
      weight = FontWeight.w600;
    }
    final iconColor = s.disabled
        ? NgKit.disabledText
        : s.destructive
        ? NgKit.error
        : hot
        ? tokens.accent
        : (current && small ? tokens.textPrimary : tokens.textTertiary);
    // A disabled row's second line says why, so it stays readable (t2).
    final captionColor = s.disabled
        ? tokens.textSecondary
        : hot
        ? tokens.textSecondary
        : tokens.textTertiary;

    final body = Row(
      children: [
        if (leading != null) ...[
          leading!,
          const SizedBox(width: 10),
        ] else if (icon != null) ...[
          NgGlyph(icon!, size: 16, color: iconColor),
          const SizedBox(width: 10),
        ],
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style:
                    labelStyle ?? NgKit.text(14, 20, warn && !hot ? tokens.textTertiary : labelColor, weight: weight),
              ),
              if (error != null)
                Row(
                  children: [
                    NgGlyph('alert', size: 12, color: NgKit.error),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        error!,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: NgKit.text(12, 16, NgKit.error, weight: FontWeight.w500),
                      ),
                    ),
                  ],
                )
              else if (caption != null && warn)
                Row(
                  children: [
                    const NgGlyph('alert', size: 12, color: NgKit.warning),
                    const SizedBox(width: 5),
                    Flexible(
                      child: Text(
                        caption!,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: NgKit.text(12, 16, tokens.textSecondary, weight: FontWeight.w500),
                      ),
                    ),
                  ],
                )
              else if (caption != null)
                Text(
                  caption!,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: NgKit.text(12, 16, captionColor, weight: FontWeight.w500),
                ),
            ],
          ),
        ),
        if (end != null) ...[const SizedBox(width: 10), _RowEndScope(hot: hot, disabled: s.disabled, child: end!)],
      ],
    );

    return NgBox(
      width: width,
      height: h,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: ShapeDecoration(
        color: fill,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: side),
        shadows: lifted ? NgKit.lift : const [],
      ),
      child: body,
    );
  }
}

class _RowEndScope extends InheritedWidget {
  const _RowEndScope({required this.hot, required this.disabled, required super.child});

  final bool hot;
  final bool disabled;

  @override
  bool updateShouldNotify(_RowEndScope old) => old.hot != hot || old.disabled != disabled;
}

/// The right-hand ends of a list row; each reads the row's state (focused rows brighten their value, disabled
/// rows draw their control at .4).
abstract final class NgRowEnd {
  /// A value with a chevron (13/500 t2, t1 when the row is focused).
  static Widget value(String text, {bool chevron = true}) => _ValueEnd(text: text, chevron: chevron);

  /// A chevron only.
  static Widget chevron() => const _ValueEnd(text: null, chevron: true);

  /// The apricot check of the chosen row in a single-choice list.
  static Widget check() => const NgGlyph('check', size: 16, color: Color(0xFFF5F7FA), strokeWidth: 2.4);

  static Widget toggle(bool on) => _Dimmed(child: NgSwitchView(on: on));
  static Widget checkbox(bool on, {bool some = false}) => _Dimmed(
    child: NgCheckboxView(on: on, some: some),
  );
  static Widget radio(bool on) => _Dimmed(child: NgRadioView(on: on));

  /// A 20 spinner (a busy row).
  static Widget spinner() => const NgSpinnerMark(size: 18);

  /// Any widget, dimmed with the row when disabled.
  static Widget custom(Widget child) => _Dimmed(child: child);
}

class _ValueEnd extends StatelessWidget {
  const _ValueEnd({required this.text, required this.chevron});

  final String? text;
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final scope = context.dependOnInheritedWidgetOfExactType<_RowEndScope>();
    final hot = scope?.hot ?? false;
    final disabled = scope?.disabled ?? false;
    final textColor = disabled
        ? NgKit.disabledText
        : hot
        ? tokens.textPrimary
        : tokens.textSecondary;
    final glyphColor = disabled
        ? NgKit.disabledText
        : hot
        ? tokens.textPrimary
        : tokens.textTertiary;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 260),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (text != null)
            Flexible(
              child: Text(
                text!,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: NgKit.text(13, 20, textColor, weight: FontWeight.w500),
              ),
            ),
          if (text != null && chevron) const SizedBox(width: 6),
          if (chevron) NgGlyph('chev', size: 14, color: glyphColor),
        ],
      ),
    );
  }
}

class _Dimmed extends StatelessWidget {
  const _Dimmed({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final disabled = context.dependOnInheritedWidgetOfExactType<_RowEndScope>()?.disabled ?? false;
    return disabled ? Opacity(opacity: .4, child: child) : child;
  }
}

/// Switch 38 x 22, knob 16 (S3-KIT §2.7). On: apricot track, ink knob. Never focused by itself.
class NgSwitchView extends StatelessWidget {
  const NgSwitchView({super.key, required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return Container(
      width: 38,
      height: 22,
      decoration: BoxDecoration(
        color: on ? tokens.accent : const Color(0x33F5F7FA),
        borderRadius: BorderRadius.circular(11),
      ),
      child: AnimatedAlign(
        duration: tokens.focusMove,
        alignment: on ? Alignment.centerRight : Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.all(3),
          width: 16,
          height: 16,
          decoration: BoxDecoration(color: on ? tokens.accentInk : tokens.textSecondary, shape: BoxShape.circle),
        ),
      ),
    );
  }
}

/// Checkbox 18, radius 5: off a 1.5 t3 outline; on apricot with an ink tick; [some] apricot with an ink dash.
class NgCheckboxView extends StatelessWidget {
  const NgCheckboxView({super.key, required this.on, this.some = false});

  final bool on;
  final bool some;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final filled = on || some;
    return Container(
      width: 18,
      height: 18,
      decoration: ShapeDecoration(
        color: filled ? tokens.accent : null,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(5),
          side: filled ? BorderSide.none : BorderSide(color: tokens.textTertiary, width: 1.5),
        ),
      ),
      alignment: Alignment.center,
      child: some
          ? Container(
              width: 10,
              height: 2,
              decoration: BoxDecoration(color: tokens.accentInk, borderRadius: BorderRadius.circular(1)),
            )
          : on
          ? NgGlyph('check', size: 13, color: tokens.accentInk, strokeWidth: 2.6)
          : null,
    );
  }
}

/// Radio 18: off a 1.5 t3 ring; on an apricot ring and an 8 dp dot.
class NgRadioView extends StatelessWidget {
  const NgRadioView({super.key, required this.on});

  final bool on;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return Container(
      width: 18,
      height: 18,
      decoration: ShapeDecoration(
        shape: CircleBorder(side: BorderSide(color: on ? tokens.accent : tokens.textTertiary, width: 1.5)),
      ),
      alignment: Alignment.center,
      child: on
          ? Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(color: tokens.accent, shape: BoxShape.circle),
            )
          : null,
    );
  }
}

/// Slider: a 4 tall track ([width], 140 by default) at .24 with the value in apricot and a 12 knob (t1); in adjust
/// mode the knob is 16 with a 3 dp apricot ring.
class NgSliderView extends StatelessWidget {
  const NgSliderView({super.key, required this.fraction, this.width = 140, this.adjusting = false});

  final double fraction;
  final double width;
  final bool adjusting;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final f = fraction.clamp(0.0, 1.0);
    final knob = adjusting ? 16.0 : 12.0;
    return SizedBox(
      width: width,
      height: 16,
      child: Stack(
        clipBehavior: Clip.none,
        alignment: Alignment.centerLeft,
        children: [
          Container(
            height: 4,
            decoration: BoxDecoration(color: const Color(0x3DF5F7FA), borderRadius: BorderRadius.circular(2)),
          ),
          Container(
            width: width * f,
            height: 4,
            decoration: BoxDecoration(color: tokens.accent, borderRadius: BorderRadius.circular(2)),
          ),
          Positioned(
            left: width * f - knob / 2,
            top: 8 - knob / 2,
            child: Container(
              width: knob,
              height: knob,
              decoration: ShapeDecoration(
                color: tokens.textPrimary,
                shape: CircleBorder(
                  side: adjusting
                      ? BorderSide(color: tokens.accent, width: 3, strokeAlign: BorderSide.strokeAlignOutside)
                      : BorderSide.none,
                ),
                shadows: adjusting
                    ? [NgKit.cssShadow(0, 4, 12, const Color(0x99000000))]
                    : [NgKit.cssShadow(0, 2, 6, const Color(0x80000000))],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Stepper: a 28 tall capsule "‹ value ›", value 13/600 tabular (min 44 wide). In adjust mode it carries the ring
/// and the arrows turn apricot; the arrow at a limit dims.
class NgStepperView extends StatelessWidget {
  const NgStepperView({
    super.key,
    required this.value,
    this.adjusting = false,
    this.atStart = false,
    this.atEnd = false,
  });

  final String value;
  final bool adjusting;
  final bool atStart;
  final bool atEnd;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    Color arrow(bool limit) => adjusting ? (limit ? const Color(0x668B95A5) : tokens.accent) : tokens.textTertiary;
    return NgBox(
      height: 28,
      padding: const EdgeInsets.symmetric(horizontal: 4),
      decoration: ShapeDecoration(
        color: adjusting ? Color.alphaBlend(tokens.focus.fill, tokens.restFill) : tokens.restFill,
        shape: StadiumBorder(
          side: adjusting
              ? BorderSide(color: tokens.accent, width: 2.5, strokeAlign: BorderSide.strokeAlignOutside)
              : BorderSide(color: tokens.innerLine),
        ),
        shadows: adjusting ? NgKit.lift : const [],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          NgGlyph('left', size: 14, color: arrow(atStart)),
          const SizedBox(width: 4),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44),
            child: Text(
              value,
              textAlign: TextAlign.center,
              style: NgKit.text(13, 20, tokens.textPrimary, weight: FontWeight.w600, tabular: true),
            ),
          ),
          const SizedBox(width: 4),
          NgGlyph('chev', size: 14, color: arrow(atEnd)),
        ],
      ),
    );
  }
}

/// A focusable list row. Disabled rows stay focusable (their caption says why). OK runs [onPressed]. [onMenu]
/// opens the row's menu on Hold OK, the remote's Menu key, and Right (S3-SPEC §12: rows open their menu on Right
/// as well); without it Right moves on as usual.
class NgRow extends StatelessWidget {
  const NgRow({
    super.key,
    required this.label,
    required this.onPressed,
    this.caption,
    this.error,
    this.icon,
    this.leading,
    this.end,
    this.small = false,
    this.current = false,
    this.currentFill = true,
    this.destructive = false,
    this.enabled = true,
    this.focusKey,
    this.focusNode,
    this.autofocus = false,
    this.onMenu,
    this.onFocusChange,
    this.width,
    this.height,
    this.warn = false,
  });

  final String label;

  /// See [NgRowView.warn].
  final bool warn;
  final VoidCallback? onPressed;
  final VoidCallback? onMenu;
  final ValueChanged<bool>? onFocusChange;
  final String? caption;
  final String? error;
  final String? icon;
  final Widget? leading;
  final Widget? end;
  final bool small;
  final bool current;

  /// See [NgRowView.currentFill].
  final bool currentFill;
  final bool destructive;
  final bool enabled;
  final NgFocusKey? focusKey;
  final FocusNode? focusNode;
  final bool autofocus;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) => NgPressable(
    focusKey: focusKey,
    focusNode: focusNode,
    autofocus: autofocus,
    enabled: enabled,
    focusableWhenDisabled: true,
    destructive: destructive,
    chosen: current,
    onPressed: onPressed,
    onLongPress: onMenu,
    onFocusChange: onFocusChange,
    onKeyEvent: onMenu == null
        ? null
        : (node, event) {
            if (event.logicalKey != LogicalKeyboardKey.arrowRight) return KeyEventResult.ignored;
            if (event is KeyDownEvent) onMenu!();
            return KeyEventResult.handled;
          },
    semanticLabel: caption == null ? label : '$label, $caption',
    builder: (context, state) => NgRowView(
      warn: warn,
      label: label,
      state: state,
      caption: caption,
      error: error,
      icon: icon,
      leading: leading,
      end: end,
      small: small,
      current: current,
      currentFill: currentFill,
      width: width,
      height: height,
    ),
  );
}

/// A row whose OK flips a switch at once.
class NgSwitchRow extends StatelessWidget {
  const NgSwitchRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.caption,
    this.icon,
    this.enabled = true,
    this.focusKey,
    this.focusNode,
    this.autofocus = false,
    this.small = false,
  });

  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? caption;
  final String? icon;
  final bool enabled;
  final NgFocusKey? focusKey;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool small;

  @override
  Widget build(BuildContext context) => NgRow(
    label: label,
    caption: caption,
    icon: icon,
    small: small,
    enabled: enabled && onChanged != null,
    focusKey: focusKey,
    focusNode: focusNode,
    autofocus: autofocus,
    end: NgRowEnd.toggle(value),
    onPressed: () => onChanged?.call(!value),
  );
}

/// A row whose OK flips a checkbox.
class NgCheckRow extends StatelessWidget {
  const NgCheckRow({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.caption,
    this.icon,
    this.enabled = true,
    this.small = false,
    this.focusKey,
    this.focusNode,
    this.autofocus = false,
  });

  final String label;
  final bool value;
  final ValueChanged<bool>? onChanged;
  final String? caption;
  final String? icon;
  final bool enabled;
  final bool small;
  final NgFocusKey? focusKey;
  final FocusNode? focusNode;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => NgRow(
    label: label,
    caption: caption,
    icon: icon,
    small: small,
    enabled: enabled && onChanged != null,
    focusKey: focusKey,
    focusNode: focusNode,
    autofocus: autofocus,
    end: NgRowEnd.checkbox(value),
    onPressed: () => onChanged?.call(!value),
  );
}

/// One choice of a single-choice list: the chosen row has the current fill and an apricot check (no radios in
/// sheets, S3-KIT §2.6). Set [radio] for a settings page that lists its choices in the page itself (set-29).
class NgChoiceRow extends StatelessWidget {
  const NgChoiceRow({
    super.key,
    required this.label,
    required this.chosen,
    required this.onPressed,
    this.caption,
    this.icon,
    this.small = true,
    this.radio = false,
    this.enabled = true,
    this.focusKey,
    this.focusNode,
    this.autofocus = false,
    this.width,
  });

  final String label;
  final bool chosen;
  final VoidCallback? onPressed;
  final String? caption;
  final String? icon;
  final bool small;
  final bool radio;
  final bool enabled;
  final NgFocusKey? focusKey;
  final FocusNode? focusNode;
  final bool autofocus;
  final double? width;

  @override
  Widget build(BuildContext context) => NgRow(
    label: label,
    caption: caption,
    icon: icon,
    small: small && caption == null,
    current: chosen && !radio,
    enabled: enabled,
    focusKey: focusKey,
    focusNode: focusNode,
    autofocus: autofocus,
    width: width,
    end: radio ? NgRowEnd.radio(chosen) : (chosen ? NgRowEnd.check() : null),
    onPressed: onPressed,
  );
}

/// The adjust-mode row (S3-KIT §2.7) for a value with [count] steps: OK enters adjust mode, Left/Right change
/// the value live (hold repeats, faster after 600 ms), OK keeps it, Back restores the value it had on entry,
/// Up/Down keep it and move on. Values never wrap. [endBuilder] draws the control for the current index.
class NgAdjustRow extends StatefulWidget {
  const NgAdjustRow({
    super.key,
    required this.label,
    required this.index,
    required this.count,
    required this.onChanged,
    required this.endBuilder,
    this.caption,
    this.icon,
    this.enabled = true,
    this.focusKey,
    this.focusNode,
    this.autofocus = false,
    this.width,
    this.initiallyAdjusting = false,
    this.directKeys = false,
  });

  final String label;
  final int index;
  final int count;
  final ValueChanged<int> onChanged;

  /// Left and Right step the value as soon as the row has focus (no OK first), for a control that exists to be
  /// stepped, such as the timing card's offset.
  final bool directKeys;

  /// Builds the end for [index] and whether the row is adjusting.
  final Widget Function(BuildContext context, int index, bool adjusting) endBuilder;
  final String? caption;
  final String? icon;
  final bool enabled;
  final NgFocusKey? focusKey;
  final FocusNode? focusNode;
  final bool autofocus;
  final double? width;

  /// Value dialogs open with the control already adjusting.
  final bool initiallyAdjusting;

  @override
  State<NgAdjustRow> createState() => _NgAdjustRowState();
}

class _NgAdjustRowState extends State<NgAdjustRow> {
  late bool _adjusting = widget.initiallyAdjusting;
  int? _entryIndex;
  Timer? _repeat;
  DateTime? _holdStart;

  @override
  void dispose() {
    _repeat?.cancel();
    super.dispose();
  }

  void _step(int delta) {
    final next = (widget.index + delta).clamp(0, widget.count - 1);
    if (next != widget.index) widget.onChanged(next);
  }

  void _leave({required bool keep}) {
    if (!keep && _entryIndex != null && _entryIndex != widget.index) widget.onChanged(_entryIndex!);
    setState(() {
      _adjusting = false;
      _entryIndex = null;
    });
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (!widget.enabled) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final stepping =
        _adjusting ||
        (widget.directKeys && (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight));
    if (!stepping) {
      if (widget.directKeys) return KeyEventResult.ignored;
      if (key.isSelectKey && event is KeyUpEvent) {
        setState(() {
          _adjusting = true;
          _entryIndex = widget.index;
        });
        return KeyEventResult.handled;
      }
      return key.isSelectKey ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight) {
      final delta = key == LogicalKeyboardKey.arrowLeft ? -1 : 1;
      if (event is KeyDownEvent) {
        _holdStart = DateTime.now();
        _step(delta);
      } else if (event is KeyRepeatEvent) {
        final held = DateTime.now().difference(_holdStart ?? DateTime.now());
        _step(held > const Duration(milliseconds: 600) ? delta * 2 : delta);
      }
      return KeyEventResult.handled;
    }
    if (key.isSelectKey) {
      if (event is KeyUpEvent) _leave(keep: true);
      return KeyEventResult.handled;
    }
    if (key.isBackKey) {
      if (event is KeyDownEvent) _leave(keep: false);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) {
      _leave(keep: true);
      return KeyEventResult.ignored;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => NgPressable(
    focusKey: widget.focusKey,
    focusNode: widget.focusNode,
    autofocus: widget.autofocus,
    enabled: widget.enabled,
    focusableWhenDisabled: true,
    onKeyEvent: _onKey,
    onFocusChange: (focused) {
      if (!focused && _adjusting) _leave(keep: true);
    },
    onPressed: () {},
    semanticLabel: widget.label,
    builder: (context, state) => NgRowView(
      label: widget.label,
      caption: widget.caption,
      icon: widget.icon,
      width: widget.width,
      state: _adjusting ? state.copyWith(focused: false, pressed: false) : state,
      adjusting: _adjusting,
      end: widget.endBuilder(context, widget.index, _adjusting || (widget.directKeys && state.focused)),
    ),
  );
}

/// A slider row: [values] are the steps, [format] labels the current one (tabular, 38 wide, right-aligned).
class NgSliderRow extends StatelessWidget {
  const NgSliderRow({
    super.key,
    required this.label,
    required this.index,
    required this.count,
    required this.onChanged,
    required this.valueLabel,
    this.caption,
    this.enabled = true,
    this.focusKey,
    this.width,
    this.autofocus = false,
    this.directKeys = false,
  });

  final String label;
  final int index;
  final int count;
  final ValueChanged<int> onChanged;
  final String Function(int index) valueLabel;
  final String? caption;
  final bool enabled;
  final NgFocusKey? focusKey;
  final double? width;
  final bool autofocus;

  /// See [NgAdjustRow.directKeys].
  final bool directKeys;

  @override
  Widget build(BuildContext context) => NgAdjustRow(
    label: label,
    caption: caption,
    index: index,
    count: count,
    onChanged: onChanged,
    enabled: enabled,
    focusKey: focusKey,
    width: width,
    autofocus: autofocus,
    directKeys: directKeys,
    endBuilder: (context, i, adjusting) =>
        NgSliderEnd(fraction: count <= 1 ? 0 : i / (count - 1), value: valueLabel(i), adjusting: adjusting),
  );
}

/// The slider end as the boards draw it: in adjust mode the arrows show either side.
class NgSliderEnd extends StatelessWidget {
  const NgSliderEnd({super.key, required this.fraction, required this.value, this.adjusting = false});

  final double fraction;
  final String value;
  final bool adjusting;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final scope = context.dependOnInheritedWidgetOfExactType<_RowEndScope>();
    final hot = (scope?.hot ?? false) || adjusting;
    final disabled = scope?.disabled ?? false;
    final row = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (adjusting) ...[NgGlyph('left', size: 14, color: tokens.textPrimary), const SizedBox(width: 6)],
        NgSliderView(fraction: fraction, adjusting: adjusting),
        if (adjusting) ...[const SizedBox(width: 6), NgGlyph('chev', size: 14, color: tokens.textPrimary)],
        const SizedBox(width: 6),
        SizedBox(
          width: 38,
          child: Text(
            value,
            textAlign: TextAlign.right,
            maxLines: 1,
            softWrap: false,
            style: NgKit.text(
              13,
              20,
              disabled
                  ? NgKit.disabledText
                  : hot
                  ? tokens.textPrimary
                  : tokens.textSecondary,
              weight: FontWeight.w500,
              tabular: true,
            ),
          ),
        ),
      ],
    );
    return disabled ? Opacity(opacity: .4, child: row) : row;
  }
}

/// A stepper row.
class NgStepperRow extends StatelessWidget {
  const NgStepperRow({
    super.key,
    required this.label,
    required this.index,
    required this.count,
    required this.onChanged,
    required this.valueLabel,
    this.caption,
    this.enabled = true,
    this.focusKey,
    this.width,
    this.autofocus = false,
  });

  final String label;
  final int index;
  final int count;
  final ValueChanged<int> onChanged;
  final String Function(int index) valueLabel;
  final String? caption;
  final bool enabled;
  final NgFocusKey? focusKey;
  final double? width;
  final bool autofocus;

  @override
  Widget build(BuildContext context) => NgAdjustRow(
    label: label,
    caption: caption,
    index: index,
    count: count,
    onChanged: onChanged,
    enabled: enabled,
    focusKey: focusKey,
    width: width,
    autofocus: autofocus,
    endBuilder: (context, i, adjusting) => NgRowEnd.custom(
      NgStepperView(value: valueLabel(i), adjusting: adjusting, atStart: i == 0, atEnd: i == count - 1),
    ),
  );
}

/// A segmented row: in adjust mode Left/Right move across the segments.
class NgSegmentedRow extends StatelessWidget {
  const NgSegmentedRow({
    super.key,
    required this.label,
    required this.options,
    required this.index,
    required this.onChanged,
    this.caption,
    this.enabled = true,
    this.focusKey,
    this.width,
  });

  final String label;
  final List<String> options;
  final int index;
  final ValueChanged<int> onChanged;
  final String? caption;
  final bool enabled;
  final NgFocusKey? focusKey;
  final double? width;

  @override
  Widget build(BuildContext context) => NgAdjustRow(
    label: label,
    caption: caption,
    index: index,
    count: options.length,
    onChanged: onChanged,
    enabled: enabled,
    focusKey: focusKey,
    width: width,
    endBuilder: (context, i, adjusting) =>
        NgRowEnd.custom(NgSegmentedView(options: options, chosen: i, focusedIndex: adjusting ? i : null)),
  );
}
