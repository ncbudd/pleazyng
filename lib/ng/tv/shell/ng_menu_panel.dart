import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../widgets/app_icon.dart';
import '../focus/ng_focus_key.dart';
import '../focus/ng_focus_region.dart';
import '../focus/ng_focus_scope.dart';
import '../focus/ng_focus_target.dart';
import '../theme/ng_tokens.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';

/// One row of an [NgMenuPanel].
@immutable
class NgMenuItem {
  const NgMenuItem({
    required this.id,
    required this.label,
    required this.onSelect,
    this.icon,
    this.leading,
    this.trailing,
  });

  final String id;
  final String label;
  final IconData? icon;
  final Widget? leading;
  final Widget? trailing;
  final VoidCallback onSelect;
}

/// Focus keys of the menu panel.
abstract final class NgMenuPanelKeys {
  static final NgFocusKey region = NgFocusKey('menu-panel');

  static NgFocusKey item(String id) => region.child(id);
}

/// A small floating panel of rows (the profile menu). Up and Down move, Select runs the row, Left closes;
/// Back is the shell's (it closes the panel first).
class NgMenuPanel extends StatelessWidget {
  const NgMenuPanel({super.key, required this.items, required this.onClose, this.header});

  final List<NgMenuItem> items;
  final VoidCallback onClose;
  final Widget? header;

  KeyEventResult _onKey(BuildContext context, int index, KeyEvent event) {
    if (event is KeyUpEvent) {
      return SelectKeyUpSuppressor.consumeIfSuppressed(event) ? KeyEventResult.handled : KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final controller = NgFocusScope.of(context);
    if (key == LogicalKeyboardKey.arrowUp) {
      if (index > 0) controller.focus(NgMenuPanelKeys.item(items[index - 1].id));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      if (index + 1 < items.length) controller.focus(NgMenuPanelKeys.item(items[index + 1].id));
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowLeft) {
      onClose();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) return KeyEventResult.handled;
    if (event is KeyDownEvent && key.isSelectKey) {
      SelectKeyUpSuppressor.suppressSelectUntilKeyUp();
      items[index].onSelect();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return AppIconStyle(
      fill: 0,
      weight: 400,
      child: NgFocusRegion(
        regionKey: NgMenuPanelKeys.region,
        initial: items.isEmpty ? null : NgMenuPanelKeys.item(items.first.id),
        remembered: false,
        // S3 kit: the floating surface (glass .94 over the page's art, radius 20, the surface line and shadow) with
        // 12 inner padding; small kit rows, 32 tall on a 34 pitch.
        child: NgSurfaceBox(
          over: NgSurfaceOver.art,
          width: tokens.menuPanelWidth,
          padding: const EdgeInsets.all(12),
          // Scrolls when the rows are taller than the space the shell gives it (a long profile list);
          // the focused row keeps itself in view.
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (header != null) Padding(padding: const EdgeInsets.fromLTRB(12, 4, 12, 10), child: header),
                for (var i = 0; i < items.length; i++)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 1),
                    child: _NgMenuRow(item: items[i], onKey: (event) => _onKey(context, i, event)),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _NgMenuRow extends StatefulWidget {
  const _NgMenuRow({required this.item, required this.onKey});

  final NgMenuItem item;
  final KeyEventResult Function(KeyEvent event) onKey;

  @override
  State<_NgMenuRow> createState() => _NgMenuRowState();
}

class _NgMenuRowState extends State<_NgMenuRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    return NgFocusTarget(
      focusKey: NgMenuPanelKeys.item(widget.item.id),
      onKeyEvent: (node, event) => widget.onKey(event),
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        if (focused) Scrollable.ensureVisible(context, alignment: 0.5, duration: NgTokens.of(context).focusMove);
      },
      child: GestureDetector(
        onTap: widget.item.onSelect,
        child: NgRowView(
          small: true,
          state: _focused ? NgPartState.focus : NgPartState.rest,
          label: widget.item.label,
          leading:
              widget.item.leading ??
              (widget.item.icon == null
                  ? null
                  : AppIcon(
                      widget.item.icon!,
                      size: 16,
                      color: _focused ? NgTokens.of(context).accent : NgTokens.of(context).textTertiary,
                    )),
          end: widget.item.trailing,
        ),
      ),
    );
  }
}
