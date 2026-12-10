import 'package:flutter/widgets.dart';

import 'ng_glyph_data.dart';

/// A line glyph from the S3 icon set ([ngGlyphData], the boards' own 24 x 24 stroke icons), painted at [size] in
/// [color] (the ambient [IconTheme] colour when null). Strokes are round-capped at [strokeWidth] view-box units
/// (1.8: 1.2 dp at 16); elements the set marks as filled are filled.
///
/// The boards draw every icon this way, so a TV screen built from the kit matches them glyph for glyph instead
/// of approximating them with an icon font.
class NgGlyph extends StatelessWidget {
  const NgGlyph(this.name, {super.key, this.size = 16, this.color, this.strokeWidth = 1.8, this.filled = false});

  /// A key of [ngGlyphData] ("check", "chev", "alert", ...).
  final String name;
  final double size;
  final Color? color;
  final double strokeWidth;

  /// Fills the outline shapes too (a chosen star).
  final bool filled;

  /// Whether [name] is in the set.
  static bool has(String name) => ngGlyphData.containsKey(name);

  @override
  Widget build(BuildContext context) {
    final paint = color ?? IconTheme.of(context).color ?? const Color(0xFFF6EFE7);
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(painter: _GlyphPainter(ngGlyphShapes(name), paint, strokeWidth, filled: filled)),
    );
  }
}

/// One element of a glyph: a closed or open outline and how to paint it.
@immutable
class NgGlyphShape {
  const NgGlyphShape(this.path, {required this.fill, required this.stroke, this.strokeWidth});

  final Path path;
  final bool fill;
  final bool stroke;

  /// Overrides the glyph's stroke width (view-box units) when set.
  final double? strokeWidth;
}

final Map<String, List<NgGlyphShape>> _cache = {};

/// The parsed elements of glyph [name] (empty when it is not in the set).
List<NgGlyphShape> ngGlyphShapes(String name) => _cache.putIfAbsent(name, () {
  final markup = ngGlyphData[name];
  return markup == null ? const [] : parseNgGlyphMarkup(markup);
});

final RegExp _element = RegExp(r'<(path|circle|rect)\s([^>]*?)/?>');
final RegExp _attribute = RegExp(r'([\w-]+)="([^"]*)"');

/// Parses the small SVG subset the set uses: `path` (M L H V C S Q T A Z, absolute and relative), `circle` and
/// `rect` (with `rx`), each with optional `fill`, `stroke` and `stroke-width`.
@visibleForTesting
List<NgGlyphShape> parseNgGlyphMarkup(String markup) {
  final shapes = <NgGlyphShape>[];
  for (final match in _element.allMatches(markup)) {
    final attrs = {for (final a in _attribute.allMatches(match.group(2)!)) a.group(1)!: a.group(2)!};
    double n(String key) => double.tryParse(attrs[key] ?? '') ?? 0;
    final Path path;
    switch (match.group(1)) {
      case 'circle':
        path = Path()..addOval(Rect.fromCircle(center: Offset(n('cx'), n('cy')), radius: n('r')));
      case 'rect':
        final rect = Rect.fromLTWH(n('x'), n('y'), n('width'), n('height'));
        final rx = n('rx');
        path = Path()..addRRect(RRect.fromRectAndRadius(rect, Radius.circular(rx)));
      default:
        path = parseNgSvgPath(attrs['d'] ?? '');
    }
    final fill = attrs['fill'] == 'currentColor';
    final stroke = attrs['stroke'] != 'none';
    shapes.add(
      NgGlyphShape(path, fill: fill, stroke: stroke, strokeWidth: double.tryParse(attrs['stroke-width'] ?? '')),
    );
  }
  return shapes;
}

final RegExp _token = RegExp(r'[MmLlHhVvCcSsQqTtAaZz]|-?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?');

/// Converts SVG path data to a [Path].
@visibleForTesting
Path parseNgSvgPath(String d) {
  final tokens = _token.allMatches(d).map((m) => m.group(0)!).toList();
  final path = Path();
  var i = 0;
  var command = 'M';
  var current = Offset.zero;
  var start = Offset.zero;
  Offset? lastControl;
  var lastCommand = '';

  bool isCommand(String t) => RegExp(r'^[A-Za-z]$').hasMatch(t);
  double next() => double.parse(tokens[i++]);
  // Arc flags may be written without separators ("0 0 1" or "001"); the token regex splits digits greedily, so a
  // flag token of more than one digit is split here.
  final pendingFlags = <double>[];
  double flag() {
    if (pendingFlags.isNotEmpty) return pendingFlags.removeAt(0);
    final t = tokens[i++];
    if (t.length > 1 && !t.contains('.') && !t.startsWith('-')) {
      for (var k = 1; k < t.length; k++) {
        pendingFlags.add(double.parse(t[k]));
      }
      return double.parse(t[0]);
    }
    return double.parse(t);
  }

  while (i < tokens.length) {
    if (isCommand(tokens[i])) {
      command = tokens[i++];
    } else if (command == 'M') {
      command = 'L';
    } else if (command == 'm') {
      command = 'l';
    }
    final relative = command == command.toLowerCase();
    final base = relative ? current : Offset.zero;
    switch (command.toUpperCase()) {
      case 'M':
        current = base + Offset(next(), next());
        start = current;
        path.moveTo(current.dx, current.dy);
        lastControl = null;
      case 'L':
        current = base + Offset(next(), next());
        path.lineTo(current.dx, current.dy);
        lastControl = null;
      case 'H':
        current = Offset((relative ? current.dx : 0) + next(), current.dy);
        path.lineTo(current.dx, current.dy);
        lastControl = null;
      case 'V':
        current = Offset(current.dx, (relative ? current.dy : 0) + next());
        path.lineTo(current.dx, current.dy);
        lastControl = null;
      case 'C':
        final c1 = base + Offset(next(), next());
        final c2 = base + Offset(next(), next());
        final end = base + Offset(next(), next());
        path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, end.dx, end.dy);
        lastControl = c2;
        current = end;
      case 'S':
        final reflected = (lastControl != null && 'CcSs'.contains(lastCommand)) ? current * 2 - lastControl : current;
        final c2 = base + Offset(next(), next());
        final end = base + Offset(next(), next());
        path.cubicTo(reflected.dx, reflected.dy, c2.dx, c2.dy, end.dx, end.dy);
        lastControl = c2;
        current = end;
      case 'Q':
        final c = base + Offset(next(), next());
        final end = base + Offset(next(), next());
        path.quadraticBezierTo(c.dx, c.dy, end.dx, end.dy);
        lastControl = c;
        current = end;
      case 'T':
        final c = (lastControl != null && 'QqTt'.contains(lastCommand)) ? current * 2 - lastControl : current;
        final end = base + Offset(next(), next());
        path.quadraticBezierTo(c.dx, c.dy, end.dx, end.dy);
        lastControl = c;
        current = end;
      case 'A':
        final rx = next();
        final ry = next();
        final rotation = next();
        final large = flag() != 0;
        final sweep = flag() != 0;
        final end = base + Offset(next(), next());
        path.arcToPoint(end, radius: Radius.elliptical(rx, ry), rotation: rotation, largeArc: large, clockwise: sweep);
        current = end;
        lastControl = null;
      case 'Z':
        path.close();
        current = start;
        lastControl = null;
    }
    lastCommand = command;
  }
  return path;
}

class _GlyphPainter extends CustomPainter {
  _GlyphPainter(this.shapes, this.color, this.strokeWidth, {this.filled = false});

  final List<NgGlyphShape> shapes;
  final Color color;
  final double strokeWidth;
  final bool filled;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24, size.height / 24);
    for (final shape in shapes) {
      if (shape.fill || filled) {
        canvas.drawPath(
          shape.path,
          Paint()
            ..color = color
            ..style = PaintingStyle.fill
            ..isAntiAlias = true,
        );
      }
      if (shape.stroke) {
        canvas.drawPath(
          shape.path,
          Paint()
            ..color = color
            ..style = PaintingStyle.stroke
            ..strokeWidth = shape.strokeWidth ?? strokeWidth
            ..strokeCap = StrokeCap.round
            ..strokeJoin = StrokeJoin.round
            ..isAntiAlias = true,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_GlyphPainter old) =>
      !identical(old.shapes, shapes) || old.color != color || old.strokeWidth != strokeWidth || old.filled != filled;
}
