import 'package:flutter/material.dart';

import 'media_scroll_behavior.dart';

/// A wrapper widget that adds hover-activated navigation arrows to horizontal scrolling content.
/// The arrows only appear on desktop/web platforms and hide at scroll boundaries.
///
/// This widget creates and manages its own ScrollController internally. Use the [builder]
/// constructor to access the ScrollController for the scrollable child widget.
class HorizontalScrollWithArrows extends StatefulWidget {
  final Widget Function(ScrollController) builder;
  final double scrollAmount;
  final ScrollController? controller;

  const HorizontalScrollWithArrows({
    super.key,
    required this.builder,
    this.scrollAmount = 0.8, // Scroll by 80% of viewport width by default
    this.controller,
  });

  @override
  State<HorizontalScrollWithArrows> createState() => _HorizontalScrollWithArrowsState();
}

class _HorizontalScrollWithArrowsState extends State<HorizontalScrollWithArrows> {
  ScrollController? _owned;

  @override
  void dispose() {
    _owned?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Install the same behavior locally for standalone library and cast strips.
    // There is only one scrollbar hook, even inside an app with mouse controls.
    final controller = widget.controller ?? (_owned ??= ScrollController());
    return ScrollConfiguration(
      behavior: MediaScrollBehavior(
        scrollAmount: widget.scrollAmount,
      ).copyWith(dragDevices: ScrollConfiguration.of(context).dragDevices),
      child: widget.builder(controller),
    );
  }
}
