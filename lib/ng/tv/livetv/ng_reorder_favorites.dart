import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../focus/dpad_navigator.dart';
import '../../../i18n/strings.g.dart';
import '../../../models/livetv_channel.dart';
import '../../../utils/media_image_helper.dart' show ImageType;
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';
import '../parts/ng_art.dart';
import '../theme/ng_tokens.dart';

/// Opens the reorder favourites sheet in the kit's right-hand sheet. [onReorder] gets the new order each time a
/// moved channel is put down, [onRemove] each removed one, as Keith's `ReorderFavoritesSheet` did.
Future<void> showNgReorderFavorites(
  BuildContext context, {
  required List<FavoriteChannel> favorites,
  required Map<String, LiveTvChannel> channelMap,
  required void Function(List<FavoriteChannel>) onReorder,
  required void Function(FavoriteChannel) onRemove,
}) => showNgOverlay<void>(
  context,
  name: 'ltv-reorder-favorites',
  motion: NgOverlayMotion.fromRight,
  dim: NgKit.sheetDim,
  builder: (_) =>
      NgReorderFavorites(favorites: favorites, channelMap: channelMap, onReorder: onReorder, onRemove: onRemove),
);

/// One row per favourite channel. OK picks a channel up (its row shows as held), Up and Down move it, OK or Back
/// puts it down and saves the order; Hold OK (or Right) removes it from the favourites. The sheet closes when the
/// last favourite goes.
class NgReorderFavorites extends StatefulWidget {
  const NgReorderFavorites({
    super.key,
    required this.favorites,
    required this.channelMap,
    required this.onReorder,
    required this.onRemove,
  });

  final List<FavoriteChannel> favorites;
  final Map<String, LiveTvChannel> channelMap;
  final void Function(List<FavoriteChannel>) onReorder;
  final void Function(FavoriteChannel) onRemove;

  @override
  State<NgReorderFavorites> createState() => _NgReorderFavoritesState();
}

class _NgReorderFavoritesState extends State<NgReorderFavorites> {
  late final List<FavoriteChannel> _items = List.of(widget.favorites);
  String? _moving;

  /// One node per favourite so focus follows a channel that moves up or down the list.
  final Map<String, FocusNode> _nodes = {};

  FocusNode _node(FavoriteChannel fav) =>
      _nodes.putIfAbsent(fav.stableKey, () => FocusNode(debugLabel: 'fav-${fav.id}'));

  @override
  void dispose() {
    for (final n in _nodes.values) {
      n.dispose();
    }
    super.dispose();
  }

  void _put() {
    if (_moving == null) return;
    setState(() => _moving = null);
    widget.onReorder(List.of(_items));
  }

  void _move(int delta) {
    final key = _moving;
    if (key == null) return;
    final from = _items.indexWhere((f) => f.stableKey == key);
    final to = from + delta;
    if (from < 0 || to < 0 || to >= _items.length) return;
    setState(() {
      final item = _items.removeAt(from);
      _items.insert(to, item);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _nodes[key]?.requestFocus();
    });
  }

  void _remove(FavoriteChannel fav) {
    setState(() {
      _items.remove(fav);
      if (_moving == fav.stableKey) _moving = null;
    });
    widget.onRemove(fav);
    if (_items.isEmpty) Navigator.of(context).pop();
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
      if (event is KeyDownEvent) _put();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final d = t.ng.s3c.reorder;
    final tokens = NgTokens.of(context);
    return NgSheetFrame(
      title: t.liveTv.reorderFavorites,
      width: 420,
      hints: [('OK', d.hintMove), (d.holdOk, d.hintRemove)],
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: _onKey,
        child: NgSheetList(children: [for (var i = 0; i < _items.length; i++) _row(tokens, _items[i], i)]),
      ),
    );
  }

  Widget _row(NgTokens tokens, FavoriteChannel fav, int index) {
    final channel = widget.channelMap[fav.stableKey];
    final holding = _moving == fav.stableKey;
    final number = channel?.number ?? fav.vcn;
    return NgRow(
      key: ValueKey('ng-fav-${fav.stableKey}'),
      label: channel?.displayName ?? fav.title ?? fav.id,
      caption: holding ? t.ng.s3c.reorder.moving : number,
      current: holding,
      focusNode: _node(fav),
      autofocus: index == 0,
      leading: channel?.thumb == null
          ? null
          : NgArt(
              path: channel!.thumb,
              serverId: channel.serverId,
              width: 32,
              height: 32,
              type: ImageType.thumb,
              fit: BoxFit.contain,
              placeholder: false,
            ),
      onPressed: () => holding ? _put() : setState(() => _moving = fav.stableKey),
      onMenu: () => _remove(fav),
    );
  }
}
