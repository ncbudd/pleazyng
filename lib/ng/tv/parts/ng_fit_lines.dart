import 'package:flutter/widgets.dart';

import '../widgets/ng_text_fit.dart';

bool _fits(String text, TextStyle style, double maxWidth, int maxLines, TextScaler scaler) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    maxLines: maxLines,
    textScaler: scaler,
  )..layout(maxWidth: maxWidth);
  final fits = !painter.didExceedMaxLines;
  painter.dispose();
  return fits;
}

/// Collapses whitespace and puts the missing space after sentence punctuation that provider text runs together
/// ("investigation.But" -> "investigation. But"). Only after a lowercase word of 2+ letters and before a capitalised
/// word, so "U.S.A." and "Dr.Who"-style abbreviations stay as they are.
String ngTidyText(String text) => text
    .trim()
    .replaceAll(RegExp(r'\s+'), ' ')
    .replaceAllMapped(RegExp(r'([a-z]{2,}[.!?]["\u201d\u2019]?)(?=[A-Z][a-z])'), (m) => '${m[1]} ');

/// [text] in at most [maxLines] lines of [maxWidth], clamped at a word boundary with an ellipsis (the multi-line
/// form of [ngFitWords]: never mid-word, never ending on a short function word).
String ngFitLines(
  String text,
  TextStyle style,
  double maxWidth,
  int maxLines, {
  TextScaler scaler = TextScaler.noScaling,
}) {
  final trimmed = ngTidyText(text);
  if (trimmed.isEmpty || _fits(trimmed, style, maxWidth, maxLines, scaler)) return trimmed;
  final words = trimmed.split(' ');
  // The most words that still fit with the ellipsis.
  var lo = 0;
  var hi = words.length - 1;
  while (lo < hi) {
    final mid = (lo + hi + 1) ~/ 2;
    if (_fits('${words.take(mid).join(' ')}…', style, maxWidth, maxLines, scaler)) {
      lo = mid;
    } else {
      hi = mid - 1;
    }
  }
  if (lo == 0) return ngFitWords(words.first, style, maxWidth, scaler: scaler);
  var n = lo;
  while (n > 1 && ngClampStopWords.contains(words[n - 1].toLowerCase().replaceAll(RegExp(r'[^a-z]'), ''))) {
    n--;
  }
  final kept = words.take(n).join(' ').replaceFirst(RegExp(r'[\s,;:.\-–—]+$'), '');
  return '$kept…';
}

/// A text of up to [maxLines] lines clamped with [ngFitLines] to the width it is given.
class NgFitLines extends StatelessWidget {
  const NgFitLines(this.text, {super.key, required this.style, required this.maxLines});

  final String text;
  final TextStyle style;
  final int maxLines;

  /// R11 G4: a two-line title whose second line is a short tail ("Ghost in the Shell" / "2.0") is wrapped at the
  /// narrowest width that still takes two lines, so both lines carry about the same.
  static double balancedWidth(String text, TextStyle style, double maxWidth, TextScaler scaler) {
    if (maxLines2(text, style, maxWidth, scaler) != 2) return maxWidth;
    final first = _lineWidths(text, style, maxWidth, scaler);
    if (first.length != 2 || first[1] >= first[0] * 0.45) return maxWidth;
    var lo = first[0] / 2;
    var hi = maxWidth;
    for (var i = 0; i < 8; i++) {
      final mid = (lo + hi) / 2;
      if (_lineWidths(text, style, mid, scaler).length <= 2) {
        hi = mid;
      } else {
        lo = mid;
      }
    }
    return hi.ceilToDouble() + 1;
  }

  static int maxLines2(String text, TextStyle style, double width, TextScaler scaler) =>
      _lineWidths(text, style, width, scaler).length;

  static List<double> _lineWidths(String text, TextStyle style, double width, TextScaler scaler) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
      textScaler: scaler,
    )..layout(maxWidth: width);
    final lines = [for (final m in painter.computeLineMetrics()) m.width];
    painter.dispose();
    return lines;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scaler = MediaQuery.textScalerOf(context);
      final fitted = ngFitLines(text, style, constraints.maxWidth, maxLines, scaler: scaler);
      final width = maxLines == 2 && constraints.maxWidth.isFinite
          ? balancedWidth(fitted, style, constraints.maxWidth, scaler)
          : constraints.maxWidth;
      final child = Text(fitted, maxLines: maxLines, style: style, textScaler: scaler);
      return width < constraints.maxWidth ? SizedBox(width: width, child: child) : child;
    },
  );
}

/// A title that is never cut with an ellipsis while a smaller size would hold it: up to [maxLines] lines, the size
/// stepping down (to [minScale] of [style]) until the whole title fits; only below that is it clamped at a word.
class NgStepTitle extends StatelessWidget {
  const NgStepTitle(this.text, {super.key, required this.style, this.maxLines = 3, this.minScale = 0.6});

  final String text;
  final TextStyle style;
  final int maxLines;
  final double minScale;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scaler = MediaQuery.textScalerOf(context);
      final tidy = ngTidyText(text);
      final base = style.fontSize ?? 14;
      var scale = 1.0;
      var chosen = style;
      while (true) {
        chosen = style.copyWith(fontSize: base * scale);
        if (_fits(tidy, chosen, constraints.maxWidth, maxLines, scaler) || scale <= minScale) break;
        scale = (scale - 0.08).clamp(minScale, 1.0);
      }
      final fitted = ngFitLines(tidy, chosen, constraints.maxWidth, maxLines, scaler: scaler);
      return Text(fitted, maxLines: maxLines, style: chosen, textScaler: scaler);
    },
  );
}

// ignore: unused-code
/// One line that steps its size down (to [minScale]) before it is cut: a card title that fits at 92% is shown whole.
class NgStepLine extends StatelessWidget {
  const NgStepLine(this.text, {super.key, required this.style, this.minScale = 0.78});

  final String text;
  final TextStyle style;
  final double minScale;

  @override
  Widget build(BuildContext context) => NgStepTitle(text, style: style, maxLines: 1, minScale: minScale);
}
