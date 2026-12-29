import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../i18n/strings.g.dart';
import '../media/catalog_item_ref.dart';
import '../media/ids.dart';
import '../media/media_item.dart';
import '../media/media_kind.dart';
import '../media/media_server_client.dart';
import '../mixins/refreshable.dart';
import '../mixins/tab_visibility_aware.dart';
import '../navigation/main_screen_scope.dart';
import '../navigation/ui_hooks.dart';
import '../ng/tv/theme/ng_tokens.dart';
import '../profiles/active_profile_provider.dart';
import '../providers/catalog_sources_provider.dart';
import '../providers/download_provider.dart';
import '../providers/multi_server_provider.dart';
import '../providers/watch_state_store.dart';
import '../providers/watchlist_feed.dart';
import '../services/catalog/catalog_source.dart';
import '../services/catalog/library_watchlist_candidates.dart';
import '../services/local_watchlist.dart';
import '../utils/dialogs.dart';
import '../utils/media_navigation_helper.dart';
import '../utils/snackbar_helper.dart';
import '../widgets/app_icon.dart';
import '../widgets/local_watchlist_action.dart';
import '../widgets/optimized_media_image.dart';
import '../widgets/watched_indicator.dart';

enum _Order { list, title, year }

typedef _Entry = ({MediaItem item, WatchlistFeed? feed});

/// One destination across TV, desktop and touch. Sources remain separate
/// memberships: removing an entry never changes another account's copy.
class WatchlistScreen extends StatefulWidget {
  const WatchlistScreen({super.key, required this.offline, required this.wide, this.browse});

  final bool offline;
  final bool wide;
  final VoidCallback? browse;

  @override
  State<WatchlistScreen> createState() => _WatchlistScreenState();
}

class _WatchlistScreenState extends State<WatchlistScreen>
    with FocusableTab, TabVisibilityAware, ManualRefreshable, Refreshable {
  final _sourceFocus = FocusNode(debugLabel: 'Watchlist source');
  final _scroll = ScrollController();
  final _feeds = <CatalogSource, WatchlistFeed>{};
  final _removing = <String>{};
  LocalWatchlist? _local;
  String? _source;
  String _query = '';
  MediaKind? _kind;
  _Order _order = _Order.list;
  bool _visible = true;
  bool _opening = false;
  int _watchRevision = 0;
  static const _device = 'device';
  static const _all = 'all';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final list = localWatchlistOf(context, listen: true);
    final accounts = context.watch<CatalogSourcesProvider?>();
    final profile = context.watch<ActiveProfileProvider?>();
    if (_local?.profileId != list?.profileId || _local?.settings != list?.settings) {
      _local?.entries.removeListener(_changed);
      _local = list;
      _local?.entries.addListener(_changed);
      _bind(const []);
      _resetFilters();
      _removing.clear();
    }
    _bind(
      widget.offline || list == null || !(profile?.lastBindingSucceeded ?? false)
          ? const []
          : accounts?.watchlistCapableSources ?? const [],
    );
  }

  @override
  void didUpdateWidget(WatchlistScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.offline != oldWidget.offline) {
      _bind(
        widget.offline || _local == null || !(context.read<ActiveProfileProvider?>()?.lastBindingSucceeded ?? false)
            ? const []
            : context.read<CatalogSourcesProvider?>()?.watchlistCapableSources ?? const [],
      );
    }
  }

  void _bind(List<CatalogSource> sources) {
    for (final source in _feeds.keys.toList()) {
      if (!sources.contains(source)) _feeds.remove(source)!.dispose();
    }
    if (_source != _device && !sources.any((s) => s.id.name == _source)) _source = null;
    for (final source in sources) {
      if (_feeds.containsKey(source)) continue;
      final feed = WatchlistFeed(source);
      _feeds[source] = feed;
      if (_visible) {
        unawaited(feed.refresh());
      } else {
        feed.setVisible(false);
      }
      feed.addListener(_changed);
    }
    _syncPaging();
  }

  void _syncPaging() {
    final filtered = _query.isNotEmpty || _kind != null || _order != _Order.list;
    for (final feed in _feeds.values) {
      feed.setAllPages(filtered && (_source == null || feed.source.id.name == _source));
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _local?.entries.removeListener(_changed);
    for (final feed in _feeds.values) {
      feed.dispose();
    }
    _scroll.dispose();
    _sourceFocus.dispose();
    super.dispose();
  }

  @override
  void focusActiveTabIfReady() {
    if (_visible && _sourceFocus.canRequestFocus) _sourceFocus.requestFocus();
  }

  @override
  void onTabHidden() {
    _visible = false;
    for (final feed in _feeds.values) {
      feed.setVisible(false);
    }
  }

  @override
  void onTabShown() {
    _visible = true;
    if (mounted) setState(() => _watchRevision++);
    for (final feed in _feeds.values) {
      feed.setVisible(true);
    }
  }

  @override
  void manualRefresh() => unawaited(_refresh());

  @override
  void refresh() => manualRefresh();

  Future<void> _refresh() async {
    if (mounted) setState(() => _watchRevision++);
    await Future.wait([for (final feed in _feeds.values) feed.refresh()]);
  }

  void _resetFilters() {
    _query = '';
    _source = null;
    _kind = null;
    _order = _Order.list;
  }

  void _update(VoidCallback change) {
    if (!mounted) return;
    setState(change);
    _syncPaging();
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _search() async {
    final query = await showTextInputDialog(
      context,
      title: t.explore.rows.watchlist,
      labelText: t.common.search,
      initialValue: _query,
      allowEmpty: true,
      confirmText: t.common.search,
    );
    if (query != null) _update(() => _query = query.trim());
  }

  Future<void> _pick<T>(String title, Map<T, String> labels, T selected, ValueChanged<T> select) async {
    final value = await showOptionPickerDialog<T>(
      context,
      title: title,
      options: [
        for (final option in labels.entries)
          (icon: selected == option.key ? Symbols.check_rounded : null, label: option.value, value: option.key),
      ],
    );
    if (value != null) _update(() => select(value));
  }

  bool _current(LocalWatchlist local, _Entry entry) =>
      mounted &&
      identical(_local, local) &&
      localWatchlistOf(context)?.profileId == local.profileId &&
      (entry.feed == null || _feeds[entry.feed!.source] == entry.feed);

  String _label(_Entry entry) => entry.feed?.source.displayName ?? t.discover.findNext.localOnly;

  String _id(_Entry entry) => '${entry.feed?.source.id.name ?? _device}:${LocalWatchlist.keyOf(entry.item)}';

  Future<void> _remove(_Entry entry) async {
    final local = _local;
    if (local == null || !_current(local, entry) || !_removing.add(_id(entry))) return;
    try {
      final confirmed = await showConfirmDialog(
        context,
        title: t.explore.removeFromWatchlist,
        message: '${entry.item.displayTitle} · ${_label(entry)}',
        confirmText: t.explore.removeFromWatchlist,
      );
      if (!mounted || !confirmed || !_current(local, entry)) return;
      final feed = entry.feed;
      if (feed == null) {
        await changeLocalWatchlist(context, local, entry.item, saved: false);
      } else {
        final title = entry.item.catalogItem!;
        if (!await mutateWatchlistMembership(title.kind, (source: feed.source, ids: title.ids), add: false)) return;
        if (!mounted || !_current(local, entry)) return;
        feed.remove(entry.item);
        showAppSnackBar(context, '${t.explore.removedFromWatchlist} · ${_label(entry)}');
      }
      // The TV page keeps the remote on the poster that took the removed one's place.
      if (mounted && widget.wide && _visible && UiHooks.tvScreens?.watchlist == null) focusActiveTabIfReady();
    } catch (_) {
      if (mounted && _current(local, entry)) showErrorSnackBar(context, t.explore.watchlistUpdateFailed);
    } finally {
      _removing.remove(_id(entry));
    }
  }

  Future<void> _open(_Entry entry) async {
    final local = _local;
    if (_opening || local == null || !_current(local, entry)) return;
    _opening = true;
    try {
      final item = entry.item;
      if (item.isCatalogItem) {
        if (widget.offline) {
          showAppSnackBar(context, t.fileSources.errorUnavailable);
          return;
        }
        await navigateToMediaItemDetails(context, item);
        return;
      }

      // Never launch from a saved snapshot. Resolve against this profile's
      // live server, or its completed downloads when the server is down.
      final server = ServerId(item.serverId!);
      final servers = context.read<MultiServerProvider?>();
      final client = widget.offline || servers?.serverManager.isClientOnline(server) != true
          ? null
          : servers?.getClientForServer(server);
      MediaItem? fresh;
      if (client != null) {
        try {
          fresh = await client.fetchItem(item.id);
        } catch (_) {
          // A server can disappear before its online status updates.
        }
        if (!mounted || !_current(local, entry) || servers?.getClientForServer(server) != client) return;
      }
      final useDownload = fresh == null;
      if (useDownload) {
        final downloads = context.read<DownloadProvider?>();
        final candidates = item.kind == MediaKind.movie ? downloads?.downloadedMovies : downloads?.downloadedShows;
        fresh = candidates?.where((m) => m.globalKey == item.globalKey).firstOrNull;
      }
      if (fresh == null ||
          fresh.backend != item.backend ||
          fresh.kind != item.kind ||
          fresh.globalKey != item.globalKey) {
        showAppSnackBar(context, t.fileSources.errorUnavailable);
        return;
      }
      await navigateToMediaItemDetails(context, fresh, isOffline: useDownload);
    } catch (_) {
      if (mounted && _current(local, entry)) showErrorSnackBar(context, t.fileSources.errorUnavailable);
    } finally {
      _opening = false;
    }
  }

  List<_Entry> _entries(Iterable<WatchlistFeed> feeds) {
    final query = _query.toLowerCase();
    bool match(MediaItem item) =>
        (_kind == null || _kind == item.kind) && (query.isEmpty || item.displayTitle.toLowerCase().contains(query));
    final result = <_Entry>[
      if (_source == null || _source == _device)
        for (final item in _local?.entries.value.values ?? const <MediaItem>[])
          if (match(item)) (item: item, feed: null),
      for (final feed in feeds)
        for (final item in feed.items)
          if (match(item)) (item: item, feed: feed),
    ];
    if (_order != _Order.list) {
      result.sort((a, b) {
        if (_order == _Order.year) {
          final byYear = (b.item.year ?? 0).compareTo(a.item.year ?? 0);
          if (byYear != 0) return byYear;
        }
        return a.item.displayTitle.toLowerCase().compareTo(b.item.displayTitle.toLowerCase());
      });
    }
    return result;
  }

  /// The choices above the posters (which list, which kind, which order), for the chips here and the TV page.
  List<({String label, String tip, IconData icon, String glyph, bool active, VoidCallback onPressed})> _choices() {
    final sources = {
      if (_feeds.isNotEmpty) _all: t.libraries.all,
      _device: t.discover.findNext.localOnly,
      for (final source in _feeds.keys) source.id.name: source.displayName,
    };
    final types = {
      _all: t.libraries.groupings.all,
      MediaKind.movie.id: t.libraries.groupings.movies,
      MediaKind.show.id: t.libraries.groupings.shows,
    };
    final orders = {
      _Order.list: t.appIcon.defaultIcon,
      _Order.title: t.hubDetail.title,
      _Order.year: t.hubDetail.releaseYear,
    };
    final selected = _source ?? sources.keys.first;
    final kind = _kind?.id ?? _all;
    return [
      if (_feeds.isNotEmpty)
        (
          label: selected == _all ? t.explore.selectSource : sources[selected]!,
          tip: t.explore.selectSource,
          icon: Symbols.bookmark_rounded,
          glyph: 'list',
          active: _source != null,
          // A list can disconnect while its picker is open: a choice that is gone shows every list.
          onPressed: () => _pick(
            t.explore.selectSource,
            sources,
            selected,
            (s) => _source = s == _device || _feeds.keys.any((f) => f.id.name == s) ? s : null,
          ),
        ),
      (
        label: types[kind]!,
        tip: t.libraries.filters,
        icon: Symbols.filter_list_rounded,
        glyph: 'filter',
        active: _kind != null,
        onPressed: () => _pick(
          t.libraries.filters,
          types,
          kind,
          (id) => _kind = [MediaKind.movie, MediaKind.show].where((k) => k.id == id).firstOrNull,
        ),
      ),
      (
        label: _order == _Order.list ? t.libraries.sort : orders[_order]!,
        tip: t.libraries.sortBy,
        icon: Symbols.sort_rounded,
        glyph: 'sort',
        active: _order != _Order.list,
        onPressed: () => _pick(t.libraries.sortBy, orders, _order, (value) => _order = value),
      ),
    ];
  }

  Widget _controls() {
    Widget control(
      String label,
      String tip,
      IconData icon,
      VoidCallback onPressed, {
      FocusNode? focus,
      bool active = false,
    }) => Tooltip(
      message: tip,
      child: FilterChip(
        focusNode: focus,
        selected: active,
        showCheckmark: false,
        avatar: AppIcon(icon, size: 18),
        label: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 180),
          child: Text(label, overflow: TextOverflow.ellipsis),
        ),
        onSelected: (_) => onPressed(),
      ),
    );
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          // The first chip is where the tab's focus lands, and where Left opens the sidebar.
          for (final (i, choice) in _choices().indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Focus(
              canRequestFocus: false,
              onKeyEvent: i == 0 ? _toRail : null,
              child: control(
                choice.label,
                choice.tip,
                choice.icon,
                choice.onPressed,
                focus: i == 0 ? _sourceFocus : null,
                active: choice.active,
              ),
            ),
          ],
          if (_query.isNotEmpty) ...[
            const SizedBox(width: 8),
            InputChip(label: Text(_query), onPressed: _search, onDeleted: () => _update(() => _query = '')),
          ],
        ],
      ),
    );
  }

  /// The same list for the TV layer to draw: OK opens a title, its menu removes it from its own list.
  TvWatchlist _tvPage(List<WatchlistFeed> feeds, List<_Entry> items, {required bool loading, required bool filtered}) {
    final pending = feeds.where((f) => f.failed || f.hasMore).toList();
    final empty = items.isEmpty && !loading && pending.isEmpty;
    return TvWatchlist(
      title: t.explore.rows.watchlist,
      count: items.isEmpty ? null : '${items.length}${feeds.any((feed) => feed.hasMore) ? "+" : ""}',
      loading: loading,
      focusNode: _sourceFocus,
      controls: [
        for (final choice in _choices())
          TvWatchlistControl(
            // At rest a button says what it chooses; once something is chosen it shows the choice.
            label: choice.active ? choice.label : choice.tip,
            glyph: choice.glyph,
            selected: choice.active,
            onTap: choice.onPressed,
          ),
      ],
      query: _query,
      searchLabel: t.common.search,
      onSearch: (query) => _update(() => _query = query.trim()),
      refresh: _feeds.isEmpty ? null : TvSourcesAction(label: t.common.refresh, glyph: 'refresh', onTap: manualRefresh),
      cards: [
        for (final entry in items)
          TvWatchlistCard(
            id: _id(entry),
            title: entry.item.displayTitle,
            // One short line under a poster. With several lists it says which list the title is on, since a
            // title saved on two of them is here twice; otherwise the year.
            caption: _feeds.isNotEmpty && _source == null
                ? _label(entry)
                : entry.item.year != null
                ? '${entry.item.year}'
                : '',
            cover: _WatchlistCover(item: entry.item, offline: widget.offline, revision: _watchRevision),
            onTap: () => unawaited(_open(entry)),
            menu: [
              TvSourcesMenuItem(
                label: '${t.explore.removeFromWatchlist} · ${_label(entry)}',
                destructive: true,
                onTap: () => unawaited(_remove(entry)),
              ),
            ],
          ),
      ],
      more: [
        for (final feed in pending)
          TvSourcesAction(
            label: '${feed.source.displayName} · ${feed.failed ? t.common.retry : t.fileSources.loadMore}',
            glyph: feed.failed ? 'refresh' : 'down',
            enabled: !feed.loading,
            onTap: feed.failed ? feed.retry : feed.loadMore,
          ),
      ],
      emptyText: !empty
          ? null
          : filtered
          ? t.libraries.noItemsMatchFilters
          : t.explore.emptyTitle,
      emptyAction: !empty
          ? null
          : filtered
          ? TvSourcesAction(label: t.common.clear, glyph: 'x', onTap: () => _update(_resetFilters))
          : widget.browse == null
          ? null
          : TvSourcesAction(label: t.explore.addToWatchlist, glyph: 'plus', onTap: widget.browse!),
    );
  }

  KeyEventResult _toRail(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent &&
        event.logicalKey == LogicalKeyboardKey.arrowLeft &&
        MainScreenFocusScope.of(context, listen: false) != null) {
      MainScreenFocusScope.focusSidebarOf(context);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final feeds = _feeds.values.where((feed) => _source == null || _source == feed.source.id.name).toList();
    final items = _entries(feeds);
    final loading = feeds.any((feed) => feed.loading);
    final filtered = _kind != null || _query.isNotEmpty;
    final tv = widget.wide ? UiHooks.tvScreens?.watchlist : null;
    if (tv != null) {
      final page = tv(context, _tvPage(feeds, items, loading: loading, filtered: filtered));
      if (page != null) return page;
    }
    final tokens = widget.wide ? NgTokens.of(context) : null;
    final inset = tokens == null ? 16.0 : tokens.contentLeft - tokens.railRestWidth;
    final right = tokens?.contentRightInset ?? 16.0;
    return Scaffold(
      backgroundColor: widget.wide ? Colors.transparent : null,
      body: SafeArea(
        child: Padding(
          padding: EdgeInsetsDirectional.fromSTEB(inset, widget.wide ? 20 : 8, right, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      t.explore.rows.watchlist,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: tokens?.pageTitle ?? Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  if (items.isNotEmpty)
                    Text(
                      '${items.length}${feeds.any((feed) => feed.hasMore) ? "+" : ""}',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  IconButton(tooltip: t.common.search, icon: const AppIcon(Symbols.search_rounded), onPressed: _search),
                  if (_feeds.isNotEmpty)
                    IconButton(
                      tooltip: t.common.refresh,
                      icon: const AppIcon(Symbols.refresh_rounded),
                      onPressed: manualRefresh,
                    ),
                ],
              ),
              _controls(),
              const SizedBox(height: 8),
              SizedBox(height: 2, child: loading ? const LinearProgressIndicator() : null),
              Expanded(
                child: LayoutBuilder(
                  builder: (context, size) {
                    final columns = (size.maxWidth / (widget.wide ? 164 : 140)).floor().clamp(1, 9);
                    const gap = 14.0;
                    final width = (size.maxWidth - (columns - 1) * gap) / columns;
                    final footer = feeds.where((f) => f.failed || f.hasMore);
                    return RefreshIndicator(
                      onRefresh: _refresh,
                      child: CustomScrollView(
                        controller: _scroll,
                        physics: const AlwaysScrollableScrollPhysics(),
                        slivers: [
                          if (items.isNotEmpty)
                            SliverPadding(
                              padding: const EdgeInsets.symmetric(vertical: 10),
                              sliver: SliverGrid.builder(
                                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: columns,
                                  crossAxisSpacing: gap,
                                  mainAxisSpacing: gap,
                                  mainAxisExtent: width * 1.5 + MediaQuery.textScalerOf(context).scale(54),
                                ),
                                itemCount: items.length,
                                itemBuilder: (context, i) {
                                  final entry = items[i];
                                  return Focus(
                                    key: ValueKey(_id(entry)),
                                    canRequestFocus: false,
                                    onKeyEvent: i % columns == 0 ? _toRail : null,
                                    child: _WatchlistCard(
                                      entry: entry,
                                      source: _label(entry),
                                      offline: widget.offline,
                                      revision: _watchRevision,
                                      onOpen: () => _open(entry),
                                      onRemove: () => _remove(entry),
                                    ),
                                  );
                                },
                              ),
                            ),
                          for (final feed in footer)
                            SliverToBoxAdapter(
                              child: Center(
                                child: TextButton.icon(
                                  icon: AppIcon(feed.failed ? Symbols.refresh_rounded : Symbols.expand_more_rounded),
                                  label: Text(
                                    '${feed.source.displayName} · ${feed.failed ? t.common.retry : t.fileSources.loadMore}',
                                  ),
                                  onPressed: feed.loading
                                      ? null
                                      : feed.failed
                                      ? feed.retry
                                      : feed.loadMore,
                                ),
                              ),
                            ),
                          if (items.isEmpty && !loading && !feeds.any((feed) => feed.failed || feed.hasMore))
                            SliverFillRemaining(
                              hasScrollBody: false,
                              child: Center(
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const AppIcon(Symbols.bookmark_border_rounded, size: 48),
                                    const SizedBox(height: 12),
                                    Text(
                                      filtered ? t.libraries.noItemsMatchFilters : t.explore.emptyTitle,
                                      textAlign: TextAlign.center,
                                      style: Theme.of(context).textTheme.titleMedium,
                                    ),
                                    if (filtered)
                                      TextButton(onPressed: () => _update(_resetFilters), child: Text(t.common.clear))
                                    else if (widget.browse != null)
                                      TextButton.icon(
                                        icon: const AppIcon(Symbols.bookmark_add_rounded),
                                        label: Text(t.explore.addToWatchlist),
                                        onPressed: widget.browse,
                                      ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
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

class _WatchlistCard extends StatelessWidget {
  const _WatchlistCard({
    required this.entry,
    required this.source,
    required this.offline,
    required this.revision,
    required this.onOpen,
    required this.onRemove,
  });
  final _Entry entry;
  final String source;
  final bool offline;
  final int revision;
  final VoidCallback onOpen;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final item = entry.item;
    final theme = Theme.of(context);
    final caption = [
      source,
      if (item.serverName?.isNotEmpty == true) item.serverName!,
      if (item.year != null) '${item.year}',
    ].join(' · ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            clipBehavior: Clip.antiAlias,
            margin: EdgeInsets.zero,
            child: Stack(
              fit: StackFit.expand,
              children: [
                _WatchlistCover(item: item, offline: offline, revision: revision),
                Material(
                  color: Colors.transparent,
                  child: Semantics(
                    label: '${item.displayTitle}, $caption',
                    child: InkWell(onTap: onOpen, focusColor: theme.colorScheme.primary.withValues(alpha: 0.42)),
                  ),
                ),
                PositionedDirectional(
                  top: 4,
                  end: 4,
                  child: IconButton.filled(
                    style: IconButton.styleFrom(
                      backgroundColor: Colors.black87,
                      foregroundColor: Colors.white,
                      focusColor: theme.colorScheme.primary,
                    ),
                    tooltip: '${t.explore.removeFromWatchlist} · $source',
                    icon: const AppIcon(Symbols.bookmark_rounded, fill: 1, size: 21),
                    onPressed: onRemove,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 6),
        Text(item.displayTitle, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleSmall),
        Text(caption, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.bodySmall),
      ],
    );
  }
}

/// The poster with its watched mark: the same on the card here and on the TV page's card.
class _WatchlistCover extends StatelessWidget {
  const _WatchlistCover({required this.item, required this.offline, required this.revision});

  final MediaItem item;
  final bool offline;
  final int revision;

  @override
  Widget build(BuildContext context) {
    final server = item.serverId;
    final id = server == null ? null : ServerId(server);
    final servers = context.watch<MultiServerProvider?>();
    final client = id == null || offline ? null : servers?.getClientForServer(id);
    final online = id != null && client != null && servers?.serverManager.isClientOnline(id) == true;
    final local = id == null ? null : context.read<DownloadProvider?>()?.getArtworkLocalPath(id, item.thumbPath);
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          child: OptimizedMediaImage.poster(
            client: client,
            localFilePath: local,
            imagePath: offline ? null : item.thumbPath,
            fallbackIcon: Symbols.movie_rounded,
          ),
        ),
        if (id != null && !item.isCatalogItem)
          _WatchlistIndicator(
            key: ValueKey((localWatchlistOf(context)?.profileId, item.globalKey, online ? client : null, revision)),
            item: item,
            client: online ? client : null,
          ),
      ],
    );
  }
}

/// Bookmarks deliberately omit playback history. Resolve only mounted library
/// cards, once per profile, client and refresh. Never send catalog IDs to a server.
class _WatchlistIndicator extends StatefulWidget {
  const _WatchlistIndicator({super.key, required this.item, this.client});

  final MediaItem item;
  final MediaServerClient? client;

  @override
  State<_WatchlistIndicator> createState() => _WatchlistIndicatorState();
}

class _WatchlistIndicatorState extends State<_WatchlistIndicator> {
  late final _request = widget.client?.fetchItem(widget.item.id);

  @override
  Widget build(BuildContext context) {
    final item = widget.item;
    bool matches(MediaItem m) => m.globalKey == item.globalKey && m.backend == item.backend && m.kind == item.kind;
    final downloaded = context.select<DownloadProvider?, MediaItem?>((downloads) {
      final items = item.kind == MediaKind.movie ? downloads?.downloadedMovies : downloads?.downloadedShows;
      return items?.where(matches).firstOrNull;
    });
    return FutureBuilder<MediaItem?>(
      future: _request,
      builder: (context, snapshot) {
        final fresh = snapshot.data;
        final media = fresh != null && matches(fresh) ? fresh : downloaded ?? item;
        return WatchedIndicator(
          item: context.withFreshWatchState(media),
          size: WatchedIndicatorSize.compact,
          topLeft: Directionality.of(context) == TextDirection.ltr,
        );
      },
    );
  }
}
