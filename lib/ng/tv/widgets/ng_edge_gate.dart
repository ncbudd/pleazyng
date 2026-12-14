import 'package:flutter/material.dart';

/// True below an [NgEdgeGate] while its box crosses the right safe line (48 dp in from the canvas edge) or the
/// bottom edge: a card in that state shows no caption text and no quality chip (S2 §7b: a peeking card carries
/// no cut text).
class NgEdgeCrossing extends InheritedWidget {
  const NgEdgeCrossing({super.key, required this.crossing, required super.child});

  final bool crossing;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NgEdgeCrossing>()?.crossing ?? false;

  @override
  bool updateShouldNotify(NgEdgeCrossing oldWidget) => oldWidget.crossing != crossing;
}

/// Watches where its child sits inside the canvas (it follows every scrollable above it) and tells the child
/// through [NgEdgeCrossing] when the child's box crosses the right safe line or the bottom edge.
class NgEdgeGate extends StatefulWidget {
  const NgEdgeGate({super.key, this.rightInset = 48, required this.child});

  final double rightInset;
  final Widget child;

  @override
  State<NgEdgeGate> createState() => _NgEdgeGateState();
}

class _NgEdgeGateState extends State<NgEdgeGate> {
  final List<ScrollPosition> _positions = [];
  bool _crossing = false;
  bool _scheduled = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    for (final p in _positions) {
      p.removeListener(_schedule);
    }
    _positions.clear();
    context.visitAncestorElements((element) {
      if (element is StatefulElement && element.state is ScrollableState) {
        final position = (element.state as ScrollableState).position;
        position.addListener(_schedule);
        _positions.add(position);
      }
      return true;
    });
    _schedule();
  }

  @override
  void dispose() {
    for (final p in _positions) {
      p.removeListener(_schedule);
    }
    super.dispose();
  }

  void _schedule() {
    if (_scheduled || !mounted) return;
    _scheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scheduled = false;
      if (mounted) _measure();
    });
  }

  void _measure() {
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return;
    final canvas = MediaQuery.sizeOf(context);
    final toGlobal = box.getTransformTo(null);
    final scale = toGlobal.getMaxScaleOnAxis();
    if (scale <= 0) return;
    final origin = MatrixUtils.transformPoint(toGlobal, Offset.zero);
    final right = origin.dx / scale + box.size.width;
    final bottom = origin.dy / scale + box.size.height;
    final crossing = right > canvas.width - widget.rightInset + 1 || bottom > canvas.height + 1;
    if (crossing != _crossing) setState(() => _crossing = crossing);
  }

  @override
  Widget build(BuildContext context) {
    _schedule();
    return NgEdgeCrossing(crossing: _crossing, child: widget.child);
  }
}
