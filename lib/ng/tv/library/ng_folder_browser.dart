import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../media/media_library.dart';
import '../../../widgets/watched_indicator.dart';
import '../../core/library/ng_library_data.dart' show NgFolderData;
import '../../core/home/home_row.dart' show HomeCardShape;
import '../focus/ng_focus_key.dart';
import '../focus/ng_focus_scope.dart';
import '../focus/ng_focus_target.dart';
import '../home/ng_captions.dart';
import '../home/ng_home_cards.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_rows.dart';
import '../kit/ng_states.dart';
import '../theme/ng_tokens.dart';
import 'ng_library_actions.dart';

class NgFolderBrowser extends StatefulWidget {
  const NgFolderBrowser({
    super.key,
    required this.data,
    required this.library,
    required this.actions,
    required this.keyFor,
    required this.onUp,
    required this.onLeft,
    this.onDepthChanged,
    this.scroll,
  });

  final NgFolderData data;
  final MediaLibrary library;
  final NgLibraryActions actions;

  /// The focus key of row [index].
  final NgFocusKey Function(int index) keyFor;

  /// Up from the first row.
  final VoidCallback onUp;

  /// Left from any row (the rail).
  final VoidCallback onLeft;
  final VoidCallback? onDepthChanged;
  final ScrollController? scroll;

  @override
  State<NgFolderBrowser> createState() => NgFolderBrowserState();
}

class NgFolderBrowserState extends State<NgFolderBrowser> {
  final List<MediaItem> _path = [];
  List<MediaItem>? _items;
  bool _failed = false;
  int _epoch = 0;
  late final ScrollController _ownScroll = ScrollController();

  ScrollController get _scroll => widget.scroll ?? _ownScroll;

  /// Whether Back has a folder to leave.
  bool get canGoUp => _path.isNotEmpty;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    _ownScroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool refocus = false}) async {
    final epoch = ++_epoch;
    setState(() {
      _items = null;
      _failed = false;
    });
    try {
      final items = _path.isEmpty
          ? await widget.data.folderRoots(widget.library)
          : await widget.data.folderChildren(widget.library, _path.last);
      if (!mounted || epoch != _epoch) return;
      setState(() => _items = items);
    } catch (_) {
      if (!mounted || epoch != _epoch) return;
      setState(() => _failed = true);
    }
    widget.onDepthChanged?.call();
    _focusFirstSoon(refocus);
  }

  void _focusFirstSoon(bool refocus) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || (_items?.isEmpty ?? true)) return;
      if (_scroll.hasClients) _scroll.jumpTo(0);
      if (refocus) NgFocusScope.maybeOf(context)?.focus(widget.keyFor(0));
    });
  }

  /// Goes one folder up; false when already at the top.
  bool up() {
    if (_path.isEmpty) return false;
    _path.removeLast();
    unawaited(_load(refocus: true));
    return true;
  }

  void _open(MediaItem item) {
    if (item.kind == MediaKind.folder) {
      _path.add(item);
      unawaited(_load(refocus: true));
    } else {
      widget.actions.open(context, item);
    }
  }

  bool _onKey(int index, int count, NgCardKey key) {
    final items = _items!;
    switch (key) {
      case NgCardKey.up:
        if (index == 0) {
          widget.onUp();
        } else {
          _focusRow(index - 1);
        }
        return true;
      case NgCardKey.down:
        if (index + 1 < count) _focusRow(index + 1);
        return true;
      case NgCardKey.left:
        widget.onLeft();
        return true;
      case NgCardKey.right:
        return true;
      case NgCardKey.select:
        _open(items[index]);
        return true;
      case NgCardKey.play:
        if (items[index].kind != MediaKind.folder) widget.actions.play(context, items[index]);
        return true;
      case NgCardKey.menu:
        return false;
    }
  }

  bool _onRowKey(BuildContext itemContext, int index, int count, NgCardKey key) {
    if (key == NgCardKey.menu) {
      final items = _items;
      if (items == null || index >= items.length || items[index].kind == MediaKind.folder) return false;
      widget.actions.showMenu(itemContext);
      return true;
    }
    return _onKey(index, count, key);
  }

  void _focusRow(int index) {
    final focus = NgFocusScope.maybeOf(context);
    focus?.focus(widget.keyFor(index));
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final tokens = NgTokens.of(context);
    if (_failed) {
      return Align(
        alignment: Alignment.topLeft,
        child: Text(t.ng.loadFailed, style: tokens.body),
      );
    }
    if (items == null) return const SizedBox.shrink();
    if (items.isEmpty) {
      return Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: const EdgeInsets.only(top: 24),
          child: NgStateBlock(icon: 'folder', title: t.ng.b11.library.emptyFolder, body: ''),
        ),
      );
    }
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.only(top: 16, right: 72, bottom: 120),
      clipBehavior: Clip.none,
      itemExtent: 56,
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        Widget row(BuildContext itemContext) => _FolderRow(
          key: ValueKey('ng-folder-${item.globalKey}'),
          item: item,
          focusKey: widget.keyFor(index),
          onKey: (key) => _onRowKey(itemContext, index, items.length, key),
        );
        if (item.kind == MediaKind.folder) return row(context);
        return widget.actions.decorate(context, item, Builder(builder: row));
      },
    );
  }
}

class _FolderRow extends StatefulWidget {
  const _FolderRow({super.key, required this.item, required this.focusKey, required this.onKey});

  final MediaItem item;
  final NgFocusKey focusKey;
  final bool Function(NgCardKey key) onKey;

  @override
  State<_FolderRow> createState() => _FolderRowState();
}

class _FolderRowState extends State<_FolderRow> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    final folder = item.kind == MediaKind.folder;
    final year = NgCaptions.year(item);
    return NgFocusTarget(
      focusKey: widget.focusKey,
      onKeyEvent: (node, event) => ngHandleCardKey(event, widget.onKey),
      onFocusChange: (focused) => setState(() => _focused = focused),
      child: GestureDetector(
        onTap: () => widget.onKey(NgCardKey.select),
        onLongPress: folder ? null : () => widget.onKey(NgCardKey.menu),
        child: NgRowView(
          label: year == null || folder ? item.displayTitle : '${item.displayTitle} ($year)',
          state: _focused ? NgPartState.focus : NgPartState.rest,
          height: 52,
          width: double.infinity,
          leading: SizedBox(
            width: 32,
            height: 44,
            child: WatchedArtwork(
              item: item,
              child: folder
                  ? Center(child: NgGlyph('folder', size: 22, color: NgTokens.of(context).textSecondary))
                  : ClipRRect(
                      borderRadius: BorderRadius.circular(4),
                      child: NgCardArt(item: item, shape: HomeCardShape.poster, size: const Size(32, 44)),
                    ),
            ),
          ),
          end: folder ? NgRowEnd.chevron() : null,
        ),
      ),
    );
  }
}
