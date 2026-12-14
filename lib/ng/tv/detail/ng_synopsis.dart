import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../focus/back_press.dart';
import '../../../focus/dpad_navigator.dart';
import '../home/ng_home_cards.dart' show ngHandleCardKey, NgCardKey;
import '../kit/ng_kit_theme.dart';
import '../parts/ng_fit_lines.dart';
import '../theme/ng_tokens.dart';

/// The synopsis of a movie, show or episode page (Nick 12-12): up to [maxLines] lines, a stop for the D-pad (Up from
/// the buttons), OK opens the full text in a quiet panel over the page, Back (or OK again) closes it. While the
/// panel is open Up and Down scroll it and Left and Right do nothing.
class NgSynopsis extends StatefulWidget {
  const NgSynopsis({
    super.key,
    required this.text,
    required this.width,
    required this.style,
    this.maxLines = 3,
    this.focusNode,
    this.panelMaxHeight = 240,
    this.onOpenChanged,
  });

  final String text;
  final double width;
  final TextStyle style;
  final int maxLines;
  final FocusNode? focusNode;
  final double panelMaxHeight;
  final ValueChanged<bool>? onOpenChanged;

  /// The lines [text] takes in [width] (at most [maxLines]).
  static int linesOf(String text, TextStyle style, double width, int maxLines) {
    if (text.trim().isEmpty) return 0;
    final painter = TextPainter(
      text: TextSpan(text: ngFitLines(text, style, width, maxLines), style: style),
      textDirection: TextDirection.ltr,
      maxLines: maxLines,
    )..layout(maxWidth: width);
    final n = painter.computeLineMetrics().length;
    painter.dispose();
    return n;
  }

  /// Whether [text] is longer than [maxLines] lines in [width]: only then there is more to open.
  static bool isTruncated(String text, TextStyle style, double width, int maxLines) =>
      text.trim().isNotEmpty && ngFitLines(text, style, width, maxLines) != ngTidyText(text);

  @override
  State<NgSynopsis> createState() => _NgSynopsisState();
}

class _NgSynopsisState extends State<NgSynopsis> {
  FocusNode? _own;
  bool _focused = false;
  bool _open = false;
  final ScrollController _scroll = ScrollController();
  final BackPressGate _back = BackPressGate();

  FocusNode get _node => widget.focusNode ?? (_own ??= FocusNode(debugLabel: 'ng-synopsis'));

  @override
  void dispose() {
    _own?.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _setOpen(bool open) {
    if (_open == open) return;
    setState(() => _open = open);
    widget.onOpenChanged?.call(open);
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    if (_open) {
      if (key.isBackKey) return _back.handle(event, () => _setOpen(false));
      if (event is KeyUpEvent) return KeyEventResult.handled;
      if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) {
        if (_scroll.hasClients) {
          final to = (_scroll.offset + (key == LogicalKeyboardKey.arrowDown ? 54 : -54)).clamp(
            0.0,
            _scroll.position.maxScrollExtent,
          );
          _scroll.jumpTo(to);
        }
        return KeyEventResult.handled;
      }
      if (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight) return KeyEventResult.handled;
      return ngHandleCardKey(event, (k) {
        if (k == NgCardKey.select) {
          _setOpen(false);
          return true;
        }
        return false;
      });
    }
    if (event is! KeyUpEvent && (key == LogicalKeyboardKey.arrowLeft || key == LogicalKeyboardKey.arrowRight)) {
      return KeyEventResult.handled;
    }
    return ngHandleCardKey(event, (k) {
      if (k == NgCardKey.select) {
        _setOpen(true);
        return true;
      }
      return false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final full = ngTidyText(widget.text);
    final collapsed = NgFitLines(widget.text, maxLines: widget.maxLines, style: widget.style);
    // The panel only offers more when there is more: a synopsis that fits is plain text, not a stop.
    final truncated = NgSynopsis.isTruncated(widget.text, widget.style, widget.width, widget.maxLines);
    if (!truncated && _open) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _setOpen(false);
      });
    }
    return SystemBackHandler(
      enabled: _open,
      onBack: () => _setOpen(false),
      child: Focus(
        focusNode: _node,
        canRequestFocus: truncated,
        skipTraversal: !truncated,
        onFocusChange: (f) {
          setState(() => _focused = f);
          if (!f && _open) _setOpen(false);
        },
        onKeyEvent: _onKey,
        child: GestureDetector(
          onTap: () => _node.hasFocus ? _setOpen(!_open) : _node.requestFocus(),
          child: SizedBox(
            width: widget.width,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                // The focus mark: a quiet outline around the text, outside its box so the text does not move.
                Positioned(
                  left: -10,
                  right: -10,
                  top: -6,
                  bottom: -6,
                  child: IgnorePointer(
                    child: AnimatedContainer(
                      key: const ValueKey('ng-synopsis-ring'),
                      duration: NgKit.debugFreezeMotion ? Duration.zero : const Duration(milliseconds: 120),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        color: _focused && !_open ? const Color(0x14FFFFFF) : const Color(0x00FFFFFF),
                        border: Border.all(
                          color: _focused && !_open ? tokens.focus.ring : const Color(0x00FFFFFF),
                          width: tokens.focus.ringWidth,
                        ),
                      ),
                    ),
                  ),
                ),
                Opacity(opacity: _open ? 0 : 1, child: collapsed),
                if (_open)
                  Positioned(
                    key: const ValueKey('ng-synopsis-panel'),
                    left: -16,
                    top: -12,
                    width: widget.width + 32,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: tokens.base.withValues(alpha: .94),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: const Color(0x24FFFFFF)),
                      ),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(maxHeight: widget.panelMaxHeight),
                        child: SingleChildScrollView(
                          controller: _scroll,
                          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                          child: Text(full, style: widget.style),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
