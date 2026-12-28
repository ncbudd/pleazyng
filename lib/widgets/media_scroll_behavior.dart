import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import 'app_icon.dart';

/// Give every horizontal list the same mouse controls, including nested lists.
/// Page views and single-line text fields opt out of scrollbars themselves.
class MediaScrollBehavior extends MaterialScrollBehavior {
  const MediaScrollBehavior({this.scrollAmount = .8, this.verticalScrollbars = true});

  final double scrollAmount;
  final bool verticalScrollbars;

  @override
  bool shouldNotify(covariant MediaScrollBehavior oldDelegate) =>
      scrollAmount != oldDelegate.scrollAmount || verticalScrollbars != oldDelegate.verticalScrollbars;

  @override
  Widget buildScrollbar(BuildContext context, Widget child, ScrollableDetails details) {
    final controller = details.controller;
    if (axisDirectionToAxis(details.direction) == Axis.vertical) {
      return verticalScrollbars ? super.buildScrollbar(context, child, details) : child;
    }
    if (controller == null) return child;
    return _RowPager(controller: controller, scrollAmount: scrollAmount, child: child);
  }
}

/// Some rows run behind a rail or gradient. Keep the controls in the visible area.
class MediaRowInsets extends InheritedWidget {
  const MediaRowInsets({super.key, required super.child, this.left = 0, this.right = 0});

  final double left;
  final double right;

  @override
  bool updateShouldNotify(MediaRowInsets oldWidget) => left != oldWidget.left || right != oldWidget.right;
}

class _RowPager extends StatefulWidget {
  const _RowPager({required this.controller, required this.scrollAmount, required this.child});

  final double scrollAmount;

  final ScrollController controller;
  final Widget child;

  @override
  State<_RowPager> createState() => _RowPagerState();
}

class _RowPagerState extends State<_RowPager> {
  bool _hovered = false;

  ScrollPosition? get _position {
    final controller = widget.controller;
    if (controller.positions.length != 1) return null;
    final position = controller.position;
    return position.hasContentDimensions && position.maxScrollExtent > position.minScrollExtent ? position : null;
  }

  void _wheel(PointerSignalEvent event) {
    if (event is! PointerScrollEvent || event.scrollDelta.dx != 0 || event.scrollDelta.dy == 0) return;
    final position = _position;
    if (position == null) return;
    // Let ordinary wheel motion reach the page, even at the end of a row.
    // Shift+wheel and trackpads already go to the horizontal Scrollable.
    final page = Scrollable.maybeOf(context, axis: Axis.vertical)?.position;
    if (page != null && page.hasContentDimensions && page.maxScrollExtent > page.minScrollExtent) return;
    GestureBinding.instance.pointerSignalResolver.register(event, (_) {
      position.pointerScroll(event.scrollDelta.dy);
    });
  }

  Widget _button(ScrollPosition position, {required bool right, required double inset}) {
    final forward = right == (position.axisDirection == AxisDirection.right);
    final remaining = forward ? position.extentAfter : position.extentBefore;
    if (remaining < .5) return const SizedBox.shrink();
    final strings = MaterialLocalizations.of(context);
    final label = forward ? strings.nextPageTooltip : strings.previousPageTooltip;
    return Positioned(
      left: right ? null : inset + 4,
      right: right ? inset + 4 : null,
      top: 0,
      bottom: 0,
      child: Center(
        child: ExcludeFocus(
          child: IconButton.filled(
            tooltip: label,
            style: IconButton.styleFrom(
              backgroundColor: const Color(0xE51A1D24),
              foregroundColor: Colors.white,
              side: const BorderSide(color: Colors.white38),
              minimumSize: const Size.square(32),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              padding: EdgeInsets.zero,
            ),
            icon: AppIcon(
              right ? Symbols.chevron_right_rounded : Symbols.chevron_left_rounded,
              textDirection: TextDirection.ltr,
            ),
            onPressed: () {
              final step = math.min(remaining, position.viewportDimension * widget.scrollAmount);
              final target = position.pixels + (forward ? step : -step);
              if (MediaQuery.disableAnimationsOf(context)) {
                position.jumpTo(target);
              } else {
                unawaited(
                  position.animateTo(target, duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic),
                );
              }
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final insets = context.dependOnInheritedWidgetOfExactType<MediaRowInsets>();
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Listener(
        onPointerSignal: _wheel,
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (notification) {
            if (_hovered && notification.depth == 0) setState(() {});
            return false;
          },
          child: Stack(
            fit: StackFit.passthrough,
            clipBehavior: Clip.none,
            children: [
              widget.child,
              if (_hovered)
                Positioned.fill(
                  child: ListenableBuilder(
                    listenable: widget.controller,
                    builder: (context, _) {
                      final position = _position;
                      if (position == null) return const SizedBox.shrink();
                      return Stack(
                        children: [
                          _button(position, right: false, inset: insets?.left ?? 0),
                          _button(position, right: true, inset: insets?.right ?? 0),
                        ],
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
