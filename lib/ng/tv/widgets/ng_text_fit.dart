import 'package:flutter/widgets.dart';
import '../parts/ng_fit_lines.dart';

/// Words a clamped line may not end on (S2-SPEC §2 "Type"): the clamp backs up one more word.
const Set<String> ngClampStopWords = {
  'the',
  'a',
  'an',
  'of',
  'and',
  'to',
  'in',
  'on',
  'for',
  'with',
  'as',
  'at',
  'by',
  'its',
  'his',
  'her',
  'is',
  'but',
  'or',
  'so',
  'nor',
  'yet',
};

const String _ellipsis = '…';

double _width(String text, TextStyle style, TextScaler scaler) {
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
    maxLines: 1,
    textScaler: scaler,
  )..layout();
  final width = painter.width;
  painter.dispose();
  return width;
}

/// [text] clamped to [maxWidth] at a word boundary with an ellipsis, never cut mid-word and never ending on a
/// short function word ([ngClampStopWords]); the whole text when it fits. A first word that does not fit on its
/// own is the only case that falls back to a character clamp.
String ngFitWords(String text, TextStyle style, double maxWidth, {TextScaler scaler = TextScaler.noScaling}) {
  final trimmed = text.trim();
  if (trimmed.isEmpty || _width(trimmed, style, scaler) <= maxWidth) return trimmed;
  final words = trimmed.split(RegExp(r'\s+'));
  for (var count = words.length - 1; count >= 1; count--) {
    var end = count;
    while (end > 1 && ngClampStopWords.contains(_bare(words[end - 1]))) {
      end--;
    }
    final candidate = '${_stripTrailingPunctuation(words.take(end).join(' '))}$_ellipsis';
    if (_width(candidate, style, scaler) <= maxWidth) return candidate;
  }
  // One very long word: clamp by characters.
  final first = words.first;
  for (var length = first.length - 1; length > 0; length--) {
    final candidate = '${first.substring(0, length)}$_ellipsis';
    if (_width(candidate, style, scaler) <= maxWidth) return candidate;
  }
  return _ellipsis;
}

String _bare(String word) => word.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '');

String _stripTrailingPunctuation(String text) => text.replaceFirst(RegExp(r'[\s,;:.\-–—]+$'), '');

/// A one-line text clamped with [ngFitWords] to the width it is given.
class NgFitText extends StatelessWidget {
  const NgFitText(this.text, {super.key, required this.style, this.textAlign = TextAlign.start});

  final String text;
  final TextStyle style;
  final TextAlign textAlign;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scaler = MediaQuery.textScalerOf(context);
      final fitted = constraints.maxWidth.isFinite
          ? ngFitWords(text, style, constraints.maxWidth, scaler: scaler)
          : text;
      return Text(
        fitted,
        style: style,
        maxLines: 1,
        softWrap: false,
        overflow: TextOverflow.clip,
        textAlign: textAlign,
      );
    },
  );
}

/// "Title · year" on one line at most [maxWidth] wide: the title is clamped at a word boundary and the year is
/// always kept (S2 card captions).
class NgTitleYearText extends StatelessWidget {
  const NgTitleYearText({
    super.key,
    required this.title,
    required this.year,
    required this.titleStyle,
    required this.yearStyle,
    required this.maxWidth,
    this.alignEnd = false,
  });

  final String title;
  final String? year;
  final TextStyle titleStyle;
  final TextStyle yearStyle;
  final double maxWidth;
  final bool alignEnd;

  static const String separator = ' · ';

  /// Two lines, then the size steps down (never below 84%), so a title is whole wherever a smaller size holds it
  /// (Nick 12-11); only then is it clamped at a word.
  @override
  Widget build(BuildContext context) {
    final scaler = MediaQuery.textScalerOf(context);
    final suffix = year == null || year!.isEmpty ? '' : '$separator$year';
    final base = titleStyle.fontSize ?? 13;
    var scale = 1.0;
    var style = titleStyle;
    var shown = title;
    while (true) {
      style = titleStyle.copyWith(fontSize: base * scale);
      final painter = TextPainter(
        text: TextSpan(text: '$title$suffix', style: style),
        textDirection: TextDirection.ltr,
        maxLines: 2,
        textScaler: scaler,
      )..layout(maxWidth: maxWidth);
      final fits = !painter.didExceedMaxLines;
      painter.dispose();
      if (fits || scale <= 0.84) {
        if (!fits) shown = ngFitLines(title, style, maxWidth, 2, scaler: scaler);
        break;
      }
      scale = (scale - 0.08).clamp(0.84, 1.0);
    }
    return SizedBox(
      width: maxWidth,
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(text: shown, style: style),
            if (suffix.isNotEmpty) TextSpan(text: suffix, style: yearStyle),
          ],
        ),
        maxLines: 2,
        textAlign: alignEnd ? TextAlign.end : TextAlign.start,
      ),
    );
  }
}
