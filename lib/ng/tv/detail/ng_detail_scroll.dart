import 'dart:async';

import 'package:flutter/widgets.dart';

import '../kit/ng_kit_theme.dart';

/// The backdrop and clock remain fixed. A remote moves each focused row to
/// its resting position, while a wheel or drag can reveal the same content
/// without changing focus. Rebuilds alone must not reset a manual scroll.
class NgDetailScroll extends StatefulWidget {
  const NgDetailScroll({super.key, required this.height, required this.focusOffset, required this.children});

  final double height;
  final double focusOffset;
  final List<Widget> children;

  @override
  State<NgDetailScroll> createState() => _NgDetailScrollState();
}

class _NgDetailScrollState extends State<NgDetailScroll> {
  late final _scroll = ScrollController(initialScrollOffset: widget.focusOffset, keepScrollOffset: false);

  @override
  void didUpdateWidget(NgDetailScroll oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusOffset == oldWidget.focusOffset) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final position = _scroll.position;
      final target = widget.focusOffset.clamp(position.minScrollExtent, position.maxScrollExtent);
      if (NgKit.debugFreezeMotion || MediaQuery.disableAnimationsOf(context)) {
        position.jumpTo(target);
      } else {
        unawaited(position.animateTo(target, duration: const Duration(milliseconds: 260), curve: NgKit.ease));
      }
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    controller: _scroll,
    child: SizedBox(
      width: double.infinity,
      height: widget.height,
      child: Stack(clipBehavior: Clip.none, children: widget.children),
    ),
  );
}
