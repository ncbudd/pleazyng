import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../navigation/tv_screen_hooks.dart';
import '../../../utils/app_logger.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';

/// His `PlaylistSelectionDialog` / `CollectionSelectionDialog` drawn as an NG choice panel: "New..." first, a search row
/// once there are many, then the playlists or collections his loader pages (smart playlists and collections of another
/// kind are shown but cannot be chosen). The answer is the container id, [kCreateNewContainer], or null.
Future<String?> ngContainerPicker(BuildContext context, TvContainerPickerRequest request) => showNgOverlay<String>(
  context,
  name: 'ng-container-picker',
  dim: NgKit.sheetDim,
  motion: NgOverlayMotion.fromRight,
  builder: (_) => NgContainerPicker(request: request),
);

class NgContainerPicker extends StatefulWidget {
  const NgContainerPicker({super.key, required this.request});

  final TvContainerPickerRequest request;

  @override
  State<NgContainerPicker> createState() => _NgContainerPickerState();
}

class _NgContainerPickerState extends State<NgContainerPicker> {
  static const int _pageSize = 100;
  static const int _searchThreshold = 10;

  final List<TvContainerEntry> _items = [];
  int? _total;
  bool _loading = true;
  String? _error;
  String _search = '';
  bool _disposed = false;

  bool get _hasMore => _total == null || _items.length < _total!;

  @override
  void initState() {
    super.initState();
    unawaited(_loadAll());
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  /// His picker loads a page at a time as the list is scrolled or searched; a household has tens of these, so the
  /// panel keeps asking his loader for the next page until the server's count is reached.
  Future<void> _loadAll() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      while (!_disposed && _hasMore) {
        final page = await widget.request.loadPage(_items.length, _pageSize);
        if (_disposed) return;
        setState(() {
          _items.addAll(page.entries);
          _total = page.totalCount;
        });
        if (page.entries.isEmpty) break;
      }
      if (!_disposed) setState(() => _loading = false);
    } catch (error, stackTrace) {
      appLogger.w('NG container picker: loading failed', error: error, stackTrace: stackTrace);
      if (_disposed) return;
      setState(() {
        _error = t.messages.errorLoading(error: error.toString());
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final needle = _search.toLowerCase();
    final visible = needle.isEmpty ? _items : _items.where((e) => e.title.toLowerCase().contains(needle)).toList();
    return NgSheetFrame(
      title: widget.request.title,
      hints: ngBackCloses(),
      child: NgSheetList(
        children: [
          NgRow(
            key: const ValueKey('ng-picker-new'),
            label: t.common.createNew,
            icon: 'plus',
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(kCreateNewContainer),
          ),
          if (_items.length >= _searchThreshold)
            NgRow(
              key: const ValueKey('ng-picker-search'),
              label: _search.isEmpty ? widget.request.searchHint : _search,
              icon: 'search',
              onPressed: () async {
                final text = await showNgInputDialog(
                  context,
                  title: widget.request.searchHint,
                  initial: _search,
                  required: false,
                );
                if (text != null && mounted) setState(() => _search = text.trim());
              },
            ),
          for (final entry in visible)
            NgRow(
              key: ValueKey('ng-picker-${entry.id}'),
              label: entry.title,
              caption: entry.itemCount == null ? null : t.playlists.itemCount(count: entry.itemCount!),
              icon: widget.request.collection ? 'grid' : (entry.smart ? 'gear' : 'play'),
              enabled: entry.enabled,
              onPressed: entry.enabled ? () => Navigator.of(context).pop(entry.id) : null,
            ),
          if (_error != null)
            NgRow(
              key: const ValueKey('ng-picker-retry'),
              label: _error!,
              icon: 'alert',
              end: NgRowEnd.value(t.common.retry, chevron: false),
              onPressed: () => unawaited(_loadAll()),
            )
          else if (_loading)
            NgRow(label: t.common.loading, end: NgRowEnd.spinner(), onPressed: null)
          else if (visible.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Text(widget.request.emptyMessage, style: NgKit.text(14, 20, const Color(0x99F5F7FA))),
            ),
        ],
      ),
    );
  }
}
