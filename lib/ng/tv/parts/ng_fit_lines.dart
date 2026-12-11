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

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scaler = MediaQuery.textScalerOf(context);
      return Text(
        ngFitLines(text, style, constraints.maxWidth, maxLines, scaler: scaler),
        maxLines: maxLines,
        style: style,
        textScaler: scaler,
      );
    },
  );
}
