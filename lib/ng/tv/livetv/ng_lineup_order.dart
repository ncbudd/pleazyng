import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../../../iptv/iptv_models.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';

/// His IPTV lineup order (`IptvLineupOrderScreen`) as the kit's right-hand sheet: answers with the channel ids in the
/// new order when Save is pressed, null when closed with Back.
Future<List<String>?> showNgLineupOrder(BuildContext context, List<IptvEditableChannel> channels) =>
    showNgOverlay<List<String>>(
      context,
      name: 'ng-lineup-order',
      motion: NgOverlayMotion.fromRight,
      dim: NgKit.sheetDim,
      builder: (_) => NgLineupOrder(channels: channels),
    );

/// One row per channel. OK picks a channel up (its row shows as held), Up and Down move it, OK or Back puts it down;
/// Back with nothing held closes without saving. Save sits first so a long lineup needs no scrolling to finish.
class NgLineupOrder extends StatefulWidget {
  const NgLineupOrder({super.key, required this.channels});

  final List<IptvEditableChannel> channels;

  @override
  State<NgLineupOrder> createState() => _NgLineupOrderState();
}

class _NgLineupOrderState extends State<NgLineupOrder> {
  late final List<IptvEditableChannel> _items = List.of(widget.channels);
  final FocusNode _held = FocusNode(debugLabel: 'lineup-held');
  String? _moving;

  @override
  void dispose() {
    _held.dispose();
    super.dispose();
  }

  void _move(int delta) {
    final key = _moving;
    if (key == null) return;
    final from = _items.indexWhere((c) => c.id == key);
    final to = from + delta;
    if (from < 0 || to < 0 || to >= _items.length) return;
    setState(() => _items.insert(to, _items.removeAt(from)));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _held.requestFocus();
    });
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (_moving == null || event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.arrowUp || key == LogicalKeyboardKey.arrowDown) {
      _move(key == LogicalKeyboardKey.arrowUp ? -1 : 1);
      return KeyEventResult.handled;
    }
    // Back while holding a channel puts it down; it does not close the sheet.
    if (key.isBackKey) {
      if (event is KeyDownEvent) setState(() => _moving = null);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    return NgSheetFrame(
      title: t.iptv.lineupOrder,
      width: 420,
      hints: [('OK', t.ng.s3c.reorder.hintMove)],
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: NgSheetList(
          children: [
            NgRow(
              key: const ValueKey('ng-lineup-save'),
              label: t.common.save,
              icon: 'check',
              autofocus: true,
              onPressed: () => Navigator.of(context).pop([for (final c in _items) c.id]),
            ),
            for (final c in _items) _row(c),
          ],
        ),
      ),
    );
  }

  Widget _row(IptvEditableChannel item) {
    final holding = _moving == item.id;
    return NgRow(
      key: ValueKey('ng-lineup-${item.id}'),
      label: item.displayTitle,
      caption: holding ? t.ng.s3c.reorder.moving : item.displayGroup,
      current: holding,
      focusNode: holding ? _held : null,
      onPressed: () => setState(() => _moving = holding ? null : item.id),
    );
  }
}
