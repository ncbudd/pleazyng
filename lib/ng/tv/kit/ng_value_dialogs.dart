import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../theme/ng_tokens.dart';
import 'ng_glyph.dart';
import 'ng_headers.dart';
import 'ng_kit_theme.dart';
import 'ng_overlays.dart';
import 'ng_progress.dart';

/// Value dialogs (S3-KIT kit 12): one value, the control in adjust mode from the start, OK saves, Back cancels, no
/// pills. The parts are drawn by the views below; [showNgValueDialog] runs one.

/// The hint line every value dialog ends with, 20 under the control.
class NgValueHints extends StatelessWidget {
  const NgValueHints({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 20),
    child: NgKeyHints([(t.ng.s3.kit.keyOk, t.ng.s3.kit.saves), (t.ng.s3.kit.keyBack, t.ng.s3.kit.cancels)]),
  );
}

BoxDecoration _adjusting(NgTokens t, double radius) => BoxDecoration(
  borderRadius: BorderRadius.circular(radius),
  color: Color.alphaBlend(t.focus.fill, t.restFill),
  border: Border.all(color: t.accent, width: 2.5, strokeAlign: BorderSide.strokeAlignOutside),
);

/// A number being adjusted: a dim left arrow, the value 30/36 700 with its unit in a ringed capsule, a dim right
/// arrow. At a limit that arrow fades further.
class NgNumberValueView extends StatelessWidget {
  const NgNumberValueView({super.key, required this.value, this.unit = '', this.atStart = false, this.atEnd = false});

  final String value;
  final String unit;
  final bool atStart;
  final bool atEnd;

  @override
  Widget build(BuildContext context) {
    final t = NgTokens.of(context);
    Color arrow(bool limit) => limit ? t.textTertiary.withValues(alpha: .35) : t.textTertiary;
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          NgGlyph('left', size: 16, color: arrow(atStart)),
          const SizedBox(width: 14),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: _adjusting(t, 14),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 52),
                  child: Text(
                    value,
                    textAlign: TextAlign.center,
                    style: NgKit.text(30, 36, t.textPrimary, weight: FontWeight.w700, tabular: true),
                  ),
                ),
                if (unit.isNotEmpty) ...[
                  const SizedBox(width: 4),
                  Text(unit, style: NgKit.text(13, 18, t.textSecondary, weight: FontWeight.w500)),
                ],
              ],
            ),
          ),
          const SizedBox(width: 14),
          NgGlyph('chev', size: 16, color: arrow(atEnd)),
        ],
      ),
    );
  }
}

// ignore: unused-code
/// Colour swatches, 50 x 30, radius 10, 8 apart, four to a row, the chosen one ringed (a 2 dp dark gap then the
/// apricot ring); a preview strip under them in the chosen colour.
class NgSwatchesView extends StatelessWidget {
  const NgSwatchesView({super.key, required this.colors, required this.chosen, this.preview});

  final List<Color> colors;
  final int chosen;

  /// The preview text ("Subtitle preview"); none when null.
  final String? preview;

  @override
  Widget build(BuildContext context) {
    final t = NgTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: SizedBox(
        width: 232,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < colors.length; i++)
                  Container(
                    width: 50,
                    height: 30,
                    decoration: BoxDecoration(
                      color: colors[i],
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: i == chosen
                          ? [
                              BoxShadow(color: t.accent, spreadRadius: 4.5),
                              const BoxShadow(color: Color(0xFF07080B), spreadRadius: 2),
                            ]
                          : null,
                    ),
                  ),
              ],
            ),
            if (preview != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: BoxDecoration(color: const Color(0xFF000000), borderRadius: BorderRadius.circular(8)),
                alignment: Alignment.center,
                child: Text(preview!, style: NgKit.text(16, 20, colors[chosen], weight: FontWeight.w600)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ignore: unused-code
/// A date or time in parts (month, day, year): each a column with up / value / down, the focused part ringed.
class NgDatePartsView extends StatelessWidget {
  const NgDatePartsView({super.key, required this.parts, required this.focused});

  final List<String> parts;
  final int focused;

  @override
  Widget build(BuildContext context) {
    final t = NgTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < parts.length; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: i == focused
                  ? _adjusting(t, 12)
                  : BoxDecoration(color: t.restFill, borderRadius: BorderRadius.circular(12)),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  NgGlyph('up', size: 14, color: t.textTertiary),
                  const SizedBox(height: 2),
                  Text(parts[i], style: NgKit.text(18, 22, t.textPrimary, weight: FontWeight.w700, tabular: true)),
                  const SizedBox(height: 2),
                  NgGlyph('down', size: 14, color: t.textTertiary),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ignore: unused-code
/// The key recorder: a 28 spinner, the ask 14/600 and a hint line ("Waiting 8 s · Back cancels").
class NgKeyRecorderView extends StatelessWidget {
  const NgKeyRecorderView({super.key, required this.ask, required this.waiting});

  final String ask;
  final String waiting;

  @override
  Widget build(BuildContext context) {
    final t = NgTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const NgSpinner(size: 28),
          const SizedBox(width: 12),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(ask, style: NgKit.text(14, 18, t.textPrimary, weight: FontWeight.w600)),
              Text(waiting, style: NgKit.text(12, 16, t.textTertiary, weight: FontWeight.w500, tabular: true)),
            ],
          ),
        ],
      ),
    );
  }
}

// ignore: unused-code
/// Stars in a ringed capsule: [value] in half steps out of [count]; the ones up to the value filled apricot, the
/// rest t3 outlines; the value in words after them ("4 of 5").
class NgRatingView extends StatelessWidget {
  const NgRatingView({super.key, required this.value, required this.label, this.count = 5});

  final double value;
  final int count;
  final String label;

  @override
  Widget build(BuildContext context) {
    final t = NgTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Transform.translate(
        offset: const Offset(-8, 0),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: _adjusting(t, 12),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < count; i++) ...[
                if (i > 0) const SizedBox(width: 6),
                if (value >= i + 1)
                  NgGlyph('star', size: 24, color: t.accent, filled: true)
                else if (value > i)
                  Stack(
                    children: [
                      NgGlyph('star', size: 24, color: t.textTertiary),
                      ClipRect(
                        clipper: const _HalfClip(),
                        child: NgGlyph('star', size: 24, color: t.accent, filled: true),
                      ),
                    ],
                  )
                else
                  NgGlyph('star', size: 24, color: t.textTertiary),
              ],
              const SizedBox(width: 8),
              Text(label, style: NgKit.text(13, 18, t.textSecondary, weight: FontWeight.w500, tabular: true)),
            ],
          ),
        ),
      ),
    );
  }
}

class _HalfClip extends CustomClipper<Rect> {
  const _HalfClip();

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width / 2, size.height);

  @override
  bool shouldReclip(_HalfClip oldClipper) => false;
}

/// Runs a value dialog: [builder] draws the control for the current value; Left / Right (or Up / Down when
/// [vertical]) call [step] with -1 / +1 to get the next value; OK returns it, Back returns null. Hold repeats.
Future<T?> showNgValueDialog<T>(
  BuildContext context, {
  required String title,
  required T initial,
  required T Function(T value, int delta) step,
  required Widget Function(BuildContext context, T value) builder,
  bool vertical = false,
  double width = 280,
  String name = 'ng-value-dialog',
}) => showNgOverlay<T>(
  context,
  name: name,
  builder: (context) => NgCentered(
    child: _NgValueDialog<T>(
      title: title,
      initial: initial,
      step: step,
      builder: builder,
      vertical: vertical,
      width: width,
    ),
  ),
);

class _NgValueDialog<T> extends StatefulWidget {
  const _NgValueDialog({
    required this.title,
    required this.initial,
    required this.step,
    required this.builder,
    required this.vertical,
    required this.width,
  });

  final String title;
  final T initial;
  final T Function(T value, int delta) step;
  final Widget Function(BuildContext context, T value) builder;
  final bool vertical;
  final double width;

  @override
  State<_NgValueDialog<T>> createState() => _NgValueDialogState<T>();
}

class _NgValueDialogState<T> extends State<_NgValueDialog<T>> {
  late T _value = widget.initial;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (key.isSelectKey) {
      if (event is KeyUpEvent) Navigator.of(context).pop(_value);
      return KeyEventResult.handled;
    }
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final dec = widget.vertical ? LogicalKeyboardKey.arrowDown : LogicalKeyboardKey.arrowLeft;
    final inc = widget.vertical ? LogicalKeyboardKey.arrowUp : LogicalKeyboardKey.arrowRight;
    if (key == dec || key == inc) {
      setState(() => _value = widget.step(_value, key == inc ? 1 : -1));
      return KeyEventResult.handled;
    }
    return key.isDpadDirection ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: true,
    onKeyEvent: _onKey,
    child: NgDialogCard(
      title: widget.title,
      width: widget.width,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [widget.builder(context, _value), const NgValueHints()],
      ),
    ),
  );
}
