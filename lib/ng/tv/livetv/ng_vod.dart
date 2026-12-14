import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../iptv/iptv_models.dart';
import '../../../iptv/iptv_source_repository.dart';
import '../../../iptv/iptv_vod_progress_sync_service.dart';
import '../../../screens/iptv/iptv_vod_screen.dart';
import '../../core/livetv/ng_livetv_extras_model.dart';
import '../focus/ng_focus_key.dart';
import '../focus/ng_focus_target.dart';
import '../home/ng_home_cards.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_states.dart';
import '../parts/ng_art.dart';
import '../theme/ng_tokens.dart';
import '../widgets/ng_surfaces.dart';

/// The Movies and shows tab: Keith's IPTV VOD catalogue (Xtream and Dispatcharr) as a poster grid. The chips pick
/// Movies or Series, the category, the source (when there are several) and the search text, and refresh. OK on a
/// poster opens his details screen, which plays through the shared source player.
class NgVod extends StatefulWidget {
  const NgVod({super.key, required this.source, required this.onUp, this.hostNode});

  final NgVodSource source;

  /// Up from the chips: back to the page's tabs.
  final VoidCallback onUp;
  final FocusNode? hostNode;

  @override
  State<NgVod> createState() => _NgVodState();
}

class _NgVodState extends State<NgVod> {
  final FocusNode _firstChip = FocusNode(debugLabel: 'ltv-vod-first-chip');

  @override
  void initState() {
    super.initState();
    widget.source.addListener(_changed);
    unawaited(widget.source.load());
  }

  @override
  void dispose() {
    widget.source.removeListener(_changed);
    _firstChip.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _pickCategory() async {
    final s = widget.source;
    final picked = await showNgChoiceDialog<String?>(
      context,
      title: t.iptv.category,
      current: s.categoryId,
      options: [(null, t.iptv.allCategories), for (final c in s.categories) (c.id, c.name)],
    );
    // A null result is both "All categories" and a dismissed dialog; only a change matters here.
    if (!mounted || picked == s.categoryId) return;
    s.setCategory(picked);
  }

  Future<void> _pickSource() async {
    final s = widget.source;
    final picked = await showNgChoiceDialog<String>(
      context,
      title: t.iptv.vodSource,
      current: s.sourceId,
      options: [for (final x in s.sources) (x.id, x.displayName)],
    );
    if (!mounted || picked == null || picked == s.sourceId) return;
    s.setSource(picked);
  }

  Future<void> _search() async {
    final text = await showNgInputDialog(
      context,
      title: t.iptv.searchVod,
      initial: widget.source.query,
      required: false,
    );
    if (!mounted || text == null) return;
    widget.source.setQuery(text);
  }

  KeyEventResult _onChipKey(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowUp) {
      widget.onUp();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Widget _block(String title) => Align(
    alignment: Alignment.topLeft,
    child: Padding(
      padding: const EdgeInsets.only(top: 40),
      child: NgStateBlock(icon: 'live', title: title, body: ''),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final s = widget.source;
    final d = t.ng.s3c.vod;
    if (s.noSources && !s.loading) return Focus(focusNode: widget.hostNode, child: _block(t.iptv.vodUnavailable));
    final categoryName = s.categories.where((c) => c.id == s.categoryId).firstOrNull?.name;
    final items = s.items;
    final Widget body;
    if (s.loading && items.isEmpty) {
      body = const SizedBox.shrink();
    } else if (s.error != null) {
      body = _block(s.error!);
    } else if (items.isEmpty) {
      body = _block(t.iptv.noVodItems);
    } else {
      body = GridView.builder(
        padding: const EdgeInsets.only(top: 6, bottom: 12),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 150,
          mainAxisExtent: 221,
          crossAxisSpacing: 14,
          mainAxisSpacing: 8,
        ),
        itemCount: items.length,
        itemBuilder: (context, i) => _VodCard(
          key: ValueKey('ng-vod-${items[i].id}'),
          item: items[i],
          progress: s.progressFor(items[i].id)?.fraction,
          onOpen: () => unawaited(s.open(context, items[i])),
          onMenu: () => unawaited(s.reload()),
        ),
      );
    }
    return Focus(
      focusNode: widget.hostNode,
      canRequestFocus: false,
      skipTraversal: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _onChipKey,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  NgChip(
                    key: const ValueKey('ng-vod-chip-movie'),
                    label: t.iptv.movies,
                    chosen: s.kind == IptvVodKind.movie,
                    focusNode: _firstChip,
                    onPressed: () => s.setKind(IptvVodKind.movie),
                  ),
                  const SizedBox(width: 8),
                  NgChip(
                    key: const ValueKey('ng-vod-chip-series'),
                    label: t.iptv.series,
                    chosen: s.kind == IptvVodKind.series,
                    onPressed: () => s.setKind(IptvVodKind.series),
                  ),
                  if (s.categories.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    NgChip(
                      key: const ValueKey('ng-vod-chip-category'),
                      label: categoryName ?? t.iptv.allCategories,
                      onPressed: () => unawaited(_pickCategory()),
                    ),
                  ],
                  if (s.sources.length > 1) ...[
                    const SizedBox(width: 8),
                    NgChip(
                      key: const ValueKey('ng-vod-chip-source'),
                      label: s.sources.where((x) => x.id == s.sourceId).firstOrNull?.displayName ?? t.iptv.vodSource,
                      onPressed: () => unawaited(_pickSource()),
                    ),
                  ],
                  const SizedBox(width: 8),
                  NgChip(
                    key: const ValueKey('ng-vod-chip-search'),
                    label: s.query.isEmpty ? t.iptv.searchVod : s.query,
                    icon: 'search',
                    onPressed: () => unawaited(_search()),
                  ),
                  const SizedBox(width: 8),
                  NgChip(
                    key: const ValueKey('ng-vod-chip-refresh'),
                    label: t.iptv.refresh,
                    icon: 'refresh',
                    enabled: !s.loading,
                    onPressed: () => unawaited(s.reload()),
                  ),
                  const SizedBox(width: 14),
                  Text(
                    d.count(n: items.length),
                    style: NgKit.text(13, 18, tokens.textTertiary, weight: FontWeight.w500, tabular: true),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Expanded(child: body),
        ],
      ),
    );
  }
}

class _VodCard extends StatefulWidget {
  const _VodCard({super.key, required this.item, required this.onOpen, required this.onMenu, this.progress});

  final IptvVodItem item;
  final double? progress;
  final VoidCallback onOpen;
  final VoidCallback onMenu;

  @override
  State<_VodCard> createState() => _VodCardState();
}

class _VodCardState extends State<_VodCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final item = widget.item;
    const size = Size(110, 165);
    final sub = [if (item.year != null) '${item.year}', if (item.kind == IptvVodKind.series) t.iptv.series].join(' · ');
    final progress = widget.progress;
    return NgFocusTarget(
      focusKey: NgFocusKey('ltv-vod/item:${item.sourceId}:${item.id}'),
      onFocusChange: (focused) => setState(() => _focused = focused),
      onKeyEvent: (node, event) => ngHandleCardKey(event, (key) {
        if (key == NgCardKey.select) {
          widget.onOpen();
          return true;
        }
        if (key == NgCardKey.menu) {
          widget.onMenu();
          return true;
        }
        return false;
      }),
      child: GestureDetector(
        onTap: widget.onOpen,
        child: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: size.width,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                NgCardFrame(
                  size: size,
                  radius: tokens.posterRadius,
                  focused: _focused,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      NgArt(path: item.posterUrl, serverId: null, width: size.width, height: size.height),
                      if (progress != null && progress > 0)
                        Align(
                          alignment: Alignment.bottomCenter,
                          child: NgProgressBar(fraction: progress),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  item.title,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: NgKit.text(14, 18, _focused ? tokens.textPrimary : tokens.textBody, weight: FontWeight.w600),
                ),
                if (sub.isNotEmpty)
                  Text(
                    sub,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w500),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Keith's `IptvVodScreen` data: the profile's VOD sources (after the progress sync), the cached then refreshed
/// categories and titles of the chosen source and kind, and the unfinished progress for the poster bars.
class AppNgVodSource extends NgVodSource {
  AppNgVodSource({required this.repository, required this.profileId});

  final IptvSourceRepository repository;
  final String profileId;

  List<IptvSourceSummary> _sources = const [];
  List<IptvVodCategory> _categories = const [];
  List<IptvVodItem> _items = const [];
  Map<String, IptvVodProgress> _progress = const {};
  String? _sourceId;
  String? _categoryId;
  IptvVodKind _kind = IptvVodKind.movie;
  String _query = '';
  bool _loading = true;
  bool _noSources = false;
  String? _error;
  int _generation = 0;
  bool _disposed = false;
  BuildContext? _syncContext;

  @override
  bool get loading => _loading;
  @override
  String? get error => _error;
  @override
  bool get noSources => _noSources;
  @override
  List<IptvSourceSummary> get sources => _sources;
  @override
  String? get sourceId => _sourceId;
  @override
  List<IptvVodCategory> get categories => _categories;
  @override
  String? get categoryId => _categoryId;
  @override
  IptvVodKind get kind => _kind;
  @override
  String get query => _query;
  @override
  List<IptvVodItem> get items {
    final q = _query.trim().toLowerCase();
    return q.isEmpty ? _items : _items.where((i) => i.title.toLowerCase().contains(q)).toList(growable: false);
  }

  @override
  IptvVodProgress? progressFor(String itemId) => _progress[itemId];

  @override
  void dispose() {
    _disposed = true;
    _generation++;
    super.dispose();
  }

  void _emit() {
    if (!_disposed) notifyListeners();
  }

  /// The progress sync wants a context (it reads the account providers); the page gives it once it is mounted.
  void attach(BuildContext context) => _syncContext = context;

  @override
  Future<void> load() async {
    try {
      final context = _syncContext;
      if (context != null && context.mounted) {
        await IptvVodProgressSyncService.instance.syncActiveProfile(
          context,
          profileId: profileId,
          repository: repository,
        );
      }
      if (_disposed) return;
      final sources = await repository.vodSources(profileId);
      if (_disposed) return;
      _sources = sources;
      _sourceId = sources.firstOrNull?.id;
      _progress = const {};
      if (sources.isEmpty) {
        _noSources = true;
        _loading = false;
        _emit();
        return;
      }
      _emit();
      await _loadCatalog();
    } on Object {
      if (_disposed) return;
      _loading = false;
      _error = t.iptv.vodUnavailable;
      _emit();
    }
  }

  Future<void> _loadCatalog() async {
    final sourceId = _sourceId;
    if (sourceId == null) return;
    final generation = ++_generation;
    bool current() => !_disposed && generation == _generation;
    _loading = true;
    _error = null;
    _emit();
    try {
      final cachedCategories = await repository.cachedVodCategories(profileId, sourceId, _kind);
      if (!current()) return;
      _categories = cachedCategories;
      _emit();
      try {
        final refreshed = await repository.fetchVodCategories(profileId, sourceId, _kind);
        if (!current()) return;
        _categories = refreshed;
        if (_categoryId != null && !refreshed.any((c) => c.id == _categoryId)) _categoryId = null;
        _emit();
      } on Object {
        if (cachedCategories.isEmpty) rethrow;
      }
      final cachedItems = await repository.cachedVodItems(profileId, sourceId, _kind, categoryId: _categoryId);
      if (!current()) return;
      _items = cachedItems;
      _emit();
      await _loadProgress(sourceId, _kind);
      if (!current()) return;
      try {
        final refreshed = await repository.fetchVodItems(profileId, sourceId, _kind, categoryId: _categoryId);
        if (!current()) return;
        _items = refreshed;
      } on Object {
        if (cachedItems.isEmpty) rethrow;
      }
      if (current()) {
        _loading = false;
        _emit();
      }
    } on Object {
      if (!current()) return;
      _loading = false;
      _error = t.iptv.vodUnavailable;
      _emit();
    }
  }

  Future<void> _loadProgress(String sourceId, IptvVodKind kind) async {
    try {
      final rows = await repository.vodProgresses(profileId, sourceId, kind);
      if (_disposed || _sourceId != sourceId || _kind != kind) return;
      final latest = <String, IptvVodProgress>{};
      for (final row in rows) {
        if (row.finished || row.positionMs <= 0) continue;
        final previous = latest[row.itemId];
        if (previous == null || row.updatedAt > previous.updatedAt) latest[row.itemId] = row;
      }
      _progress = latest;
      _emit();
    } on Object {
      // Progress is a convenience layer; an unavailable cache must not hide the catalogue.
    }
  }

  @override
  Future<void> reload() => _loadCatalog();

  @override
  void setKind(IptvVodKind kind) {
    if (_loading || kind == _kind) return;
    _kind = kind;
    _categoryId = null;
    _categories = const [];
    _items = const [];
    _progress = const {};
    _emit();
    unawaited(_loadCatalog());
  }

  @override
  void setSource(String? id) {
    if (_loading || id == _sourceId) return;
    _sourceId = id;
    _categoryId = null;
    _progress = const {};
    _emit();
    unawaited(_loadCatalog());
  }

  @override
  void setCategory(String? id) {
    if (_loading) return;
    _categoryId = id;
    _emit();
    unawaited(_loadCatalog());
  }

  @override
  void setQuery(String text) {
    _query = text.trim();
    _emit();
  }

  @override
  Future<void> open(BuildContext context, IptvVodItem item) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => IptvVodDetailsScreen(profileId: profileId, item: item),
      ),
    );
    if (_disposed || _sourceId == null) return;
    await _loadProgress(_sourceId!, _kind);
  }
}

/// The tab's host: gives the source its context for the progress sync, then draws [NgVod].
class NgVodHost extends StatefulWidget {
  const NgVodHost({super.key, required this.profileId, required this.onUp, this.hostNode});

  final String profileId;
  final VoidCallback onUp;
  final FocusNode? hostNode;

  @override
  State<NgVodHost> createState() => _NgVodHostState();
}

class _NgVodHostState extends State<NgVodHost> {
  late final AppNgVodSource _source = AppNgVodSource(
    repository: context.read<IptvSourceRepository>(),
    profileId: widget.profileId,
  )..attach(context);

  @override
  void dispose() {
    _source.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NgVod(source: _source, onUp: widget.onUp, hostNode: widget.hostNode);
}
