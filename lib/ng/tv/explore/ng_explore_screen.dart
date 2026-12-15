import '../../../utils/platform_detector.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_hub.dart';
import '../../../media/media_item.dart';
import '../../../mixins/refreshable.dart';
import '../../../mixins/tab_visibility_aware.dart';
import '../../../media/catalog_item_ref.dart';
import '../../../models/catalog/catalog_item.dart';
import '../../../models/catalog/catalog_metadata.dart';
import '../../../navigation/main_screen_scope.dart';
import '../../../providers/catalog_sources_provider.dart';
import '../../../providers/explore_provider.dart';
import 'ng_catalog_search.dart';
import '../../../screens/hub_detail_screen.dart';
import '../../../screens/settings/mdblist_explore_shelves_screen.dart';
import '../../../services/catalog/catalog_source.dart';
import '../../../utils/media_navigation_helper.dart';
import '../../../widgets/catalog_context_menu.dart';
import '../../../widgets/app_icon.dart';
import '../../../widgets/optimized_media_image.dart';
import '../../../widgets/system_clock.dart';
import '../../core/home/home_row.dart';
import '../../core/media/ng_format.dart';
import '../focus/ng_back_ladder.dart';
import '../focus/ng_focus_controller.dart';
import '../focus/ng_focus_key.dart';
import '../focus/ng_focus_region.dart';
import '../focus/ng_focus_scope.dart';
import '../home/ng_home_cards.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_progress.dart';
import '../kit/ng_rows.dart';
import '../kit/ng_states.dart';
import '../library/ng_library_grid.dart';
import 'ng_hub_grid.dart';
import '../theme/ng_obsidian.dart';
import '../theme/ng_tokens.dart';
import '../widgets/ng_surfaces.dart';

/// Focus keys of the NG TV Explore page (`hb-06`).
abstract final class NgExploreKeys {
  static final NgFocusKey root = NgFocusKey('explore');
  static final NgFocusKey pills = root.child('pills');
  static final NgFocusKey sourcePill = pills.child('source');
  static final NgFocusKey searchPill = pills.child('search');
  static final NgFocusKey retryPill = root.child('retry');
  static NgFocusKey failedRetry(String hubId) => root.child('failed').child(hubId.replaceAll('/', '_'));
  static final NgFocusKey rows = root.child('rows');
  static NgFocusKey row(int index) => rows.child('row:$index');
  static NgFocusKey item(int row, int index) => rows.child('row:$row').child('item:$index');
  static NgFocusKey viewAll(int row) => rows.child('row:$row').child('view-all');
}

/// Side-effect surface of [NgExploreScreen], injectable so widget tests stay in memory.
abstract class NgExploreActions {
  const NgExploreActions();

  Future<void> open(BuildContext context, MediaItem item);

  Future<void> showMenu(BuildContext context, CatalogItem item);

  void manageMdblistShelves(BuildContext context);

  Widget? artworkFor(MediaItem item);

  /// "View all" on a row (5.12): the NG hub grid over Keith's data, or his own screen for a hub the grid cannot
  /// serve (one that pages from its media server).
  Future<void> openHub(
    BuildContext context, {
    required MediaHub hub,
    Future<List<MediaItem>> Function()? loadItems,
    HubFilterSource? filterSource,
    int? totalResults,
  }) async {
    final Widget page = NgHubGrid.canServe(hub, loadItems: loadItems, filterSource: filterSource)
        ? NgHubGrid(
            hub: hub,
            loadItems: loadItems,
            filterSource: filterSource,
            totalResults: totalResults,
            onOpen: open,
            onMenu: (context, item) async {
              final catalogItem = item.catalogItem;
              if (catalogItem != null) await showMenu(context, catalogItem);
            },
            artworkFor: artworkFor,
          )
        : HubDetailScreen(hub: hub, loadItems: loadItems, filterSource: filterSource);
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => page));
  }
}

/// Live-app implementation of [NgExploreActions] reusing legacy navigation and catalog menus.
class AppExploreActions extends NgExploreActions {
  const AppExploreActions();

  @override
  Future<void> open(BuildContext context, MediaItem item) async {
    await navigateToMediaItem(context, item);
  }

  @override
  Future<void> showMenu(BuildContext context, CatalogItem item) async {
    await showCatalogItemMenu(context, item);
  }

  @override
  void manageMdblistShelves(BuildContext context) {
    unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MdblistExploreShelvesScreen())));
  }

  @override
  Widget? artworkFor(MediaItem item) => null;
}

/// NG TV Explore screen matching `_ref/hb-06-explore.png` (`S3-SPEC.md` §7.2 `hb-06`).
class NgExploreScreen extends StatefulWidget {
  const NgExploreScreen({
    super.key,
    this.explore,
    this.sources,
    this.actions = const AppExploreActions(),
    this.onSearch,
    this.showClock = true,
  });

  final ExploreProvider? explore;
  final CatalogSourcesProvider? sources;
  final NgExploreActions actions;

  /// Invoked when the top-right Search pill is pressed.
  final VoidCallback? onSearch;

  /// Whether to draw the top-right [SystemClock] (off in tests that freeze time or omit clock).
  final bool showClock;

  @override
  State<NgExploreScreen> createState() => NgExploreScreenState();
}

class NgExploreScreenState extends State<NgExploreScreen>
    with Refreshable, ManualRefreshable, FullRefreshable, TabVisibilityAware, FocusableTab {
  /// First poster row aligns to y 110 (`hb-06`); the pitch is 16 above the board's 198 so the focused caption clears the next title.
  static const double _rowsTop = 76;
  static final double _rowPitch = NgRowPitch.poster(NgTokens.tv);

  late ExploreProvider _explore;
  late CatalogSourcesProvider _sources;
  CatalogSourceId? _activeSourceId;
  bool _providersBound = false;

  final FocusNode _pageFocus = FocusNode(debugLabel: 'ng-explore-page');
  final ScrollController _rowsScroll = ScrollController();
  final Map<int, ScrollController> _rowScrolls = {};
  final List<VoidCallback> _removeSteps = [];

  /// The source switcher is only worth a button when there is another source to switch to.
  bool get _canPickSource => _sources.connectedSources.length > 1;

  /// The first header pill: the source switcher, or Search when it is hidden.
  NgFocusKey get _firstPill => _canPickSource ? NgExploreKeys.sourcePill : NgExploreKeys.searchPill;

  /// The footnote ("a badge means ...") sits at the very end of the list, under the last row, with its own room.
  static const double _footnoteExtent = 72;

  bool _backStepsRegistered = false;
  bool _pickerOpen = false;
  bool _pendingInitialFocus = true;

  @override
  void initState() {
    super.initState();
    _explore = widget.explore ?? context.read<ExploreProvider>();
    _sources = widget.sources ?? context.read<CatalogSourcesProvider>();
    _activeSourceId = _sources.activeSource?.id;
    _attachProviders();
    _explore.ensureFresh();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_backStepsRegistered) {
      _backStepsRegistered = true;
      _registerBackSteps();
    }
  }

  @override
  void didUpdateWidget(covariant NgExploreScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final nextExplore = widget.explore ?? context.read<ExploreProvider>();
    final nextSources = widget.sources ?? context.read<CatalogSourcesProvider>();
    if (!identical(nextExplore, _explore) || !identical(nextSources, _sources)) {
      _detachProviders();
      _explore = nextExplore;
      _sources = nextSources;
      _activeSourceId = _sources.activeSource?.id;
      _attachProviders();
      _explore.ensureFresh();
    }
  }

  void _attachProviders() {
    if (_providersBound) return;
    _explore.addListener(_onProviderChanged);
    _sources.addListener(_onProviderChanged);
    _providersBound = true;
  }

  void _detachProviders() {
    if (!_providersBound) return;
    _explore.removeListener(_onProviderChanged);
    _sources.removeListener(_onProviderChanged);
    _providersBound = false;
  }

  @override
  void dispose() {
    for (final remove in _removeSteps) {
      remove();
    }
    _detachProviders();
    _rowsScroll.dispose();
    for (final controller in _rowScrolls.values) {
      controller.dispose();
    }
    _pageFocus.dispose();
    super.dispose();
  }

  void _onProviderChanged() {
    if (!mounted) return;
    final nextSourceId = _sources.activeSource?.id;
    if (nextSourceId != _activeSourceId) {
      _activeSourceId = nextSourceId;
      _resetScrollPositions();
    }
    setState(() {});
    if (_pendingInitialFocus && _explore.rowHubs.isNotEmpty) {
      _pendingInitialFocus = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _pickerOpen) return;
        final focused = _focus?.focusedKey;
        if (focused == null || focused == NgExploreKeys.sourcePill || focused == NgExploreKeys.retryPill) {
          _focusItem(0, 0, animate: false);
        }
      });
    }
  }

  void _resetScrollPositions() {
    if (_rowsScroll.hasClients) _rowsScroll.jumpTo(0);
    for (final controller in _rowScrolls.values) {
      if (controller.hasClients) controller.jumpTo(NgObsidian.leadInset);
    }
  }

  NgFocusController? get _focus => NgFocusScope.maybeOf(context);

  bool get _hasFocus => _pageFocus.hasFocus;

  ScrollController _rowScrollFor(int row) =>
      _rowScrolls.putIfAbsent(row, () => ScrollController(initialScrollOffset: NgObsidian.leadInset));

  // ---- Back ladder ----

  void _registerBackSteps() {
    final ladder = NgBackLadderScope.maybeOf(context);
    if (ladder == null) return;
    // ASSUMED: Back returns to the first poster from the header pills or a moved poster position, and leaves
    // returning Home from the initial focus to NgShellFrame's goHome rung (open overlays pop via Navigator first).
    _removeSteps.add(
      ladder.add(
        NgBackStep(
          rung: NgBackRung.returnToFirstRegion,
          isActive: () {
            if (!_hasFocus || _pickerOpen || _explore.rowHubs.isEmpty) return false;
            final focused = _focus?.focusedKey;
            // Back from the header pills goes on toward the rail, as on the other pages (not down to a poster).
            if (focused == NgExploreKeys.sourcePill || focused == NgExploreKeys.searchPill) return false;
            return focused != null && focused != NgExploreKeys.item(0, 0);
          },
          run: () {
            _scrollRowsTo(0);
            _focusItem(0, 0);
          },
          debugLabel: 'explore return to first poster',
        ),
      ),
    );
  }

  // ---- Shell lifecycle ----

  @override
  void focusActiveTabIfReady() {
    final hubs = _explore.rowHubs;
    if (hubs.isNotEmpty && hubs.first.hub.items.isNotEmpty) {
      _pendingInitialFocus = false;
      _focusItem(0, 0, animate: false);
      return;
    }
    if (_explore.state == ExploreLoadState.error) {
      _focus?.focus(NgExploreKeys.retryPill);
      return;
    }
    if (_explore.failedHubs.isNotEmpty) {
      _focus?.focus(NgExploreKeys.failedRetry(_explore.failedHubs.first.id));
      return;
    }
    _focus?.focus(NgExploreKeys.sourcePill);
  }

  @override
  void refresh() => _explore.ensureFresh();

  @override
  void manualRefresh() => unawaited(_explore.load());

  @override
  void fullRefresh() => unawaited(_explore.load());

  @override
  void primeRefresh() {
    if (_explore.state == ExploreLoadState.initial) {
      _explore.ensureFresh();
    }
  }

  @override
  void onTabShown() => _explore.ensureFresh();

  @override
  void onTabHidden() {}

  // ---- Focus helpers ----

  void _focusSourcePill() => _focus?.focus(_firstPill);

  void _focusFirstContent() {
    final hubs = _explore.rowHubs;
    if (hubs.isNotEmpty && hubs.first.hub.items.isNotEmpty) {
      _scrollRowsTo(0);
      _focusItem(0, 0);
      return;
    }
    if (_explore.state == ExploreLoadState.error) {
      _focus?.focus(NgExploreKeys.retryPill);
      return;
    }
    if (_explore.failedHubs.isNotEmpty) {
      _focus?.focus(NgExploreKeys.failedRetry(_explore.failedHubs.first.id));
    }
  }

  void _focusItem(int row, int index, {bool animate = true}) {
    _pendingInitialFocus = false;
    final tokens = NgTokens.of(context);
    final controller = _rowScrolls[row];
    if (controller != null && controller.hasClients) {
      final pitch = tokens.posterSize.width + tokens.cardGap;
      // The row stops when the rest fits: its last card ends at the right safe edge (R7 R5 / H3); the row's trailing
      // padding holds one extra card width, which is not scrolled into.
      final lastStop = (controller.position.maxScrollExtent - tokens.posterSize.width).clamp(0.0, double.infinity);
      final target = (index * pitch).clamp(0.0, lastStop);
      if (animate) {
        unawaited(controller.animateTo(target, duration: tokens.rowScroll, curve: Curves.easeOutCubic));
      } else {
        controller.jumpTo(target);
      }
    }
    _focus?.focus(NgExploreKeys.item(row, index));
  }

  /// The focused row rests mid-screen, as on Home: the first rows sit at the top, deeper rows scroll until their
  /// row is centred in the page (with the end of the list padded so the last row can rest there too).
  void _scrollRowsTo(int row) {
    if (!_rowsScroll.hasClients) return;
    final rest = math.max(0.0, (_rowsScroll.position.viewportDimension - _rowPitch) / 2);
    final target = math.max(0.0, row * _rowPitch - rest).clamp(0.0, _rowsScroll.position.maxScrollExtent);
    unawaited(_rowsScroll.animateTo(target, duration: NgTokens.of(context).pageScroll, curve: Curves.easeOutCubic));
  }

  // ---- Key handlers ----

  bool _onSourcePillKey(NgCardKey key) {
    switch (key) {
      case NgCardKey.left:
        MainScreenFocusScope.of(context, listen: false)?.focusSidebar();
        return true;
      case NgCardKey.right:
        _focus?.focus(NgExploreKeys.searchPill);
        return true;
      case NgCardKey.down:
        _focusFirstContent();
        return true;
      case NgCardKey.up:
        return true;
      case NgCardKey.select:
        unawaited(_openSourcePicker());
        return true;
      case NgCardKey.play:
      case NgCardKey.menu:
        return false;
    }
  }

  bool _onSearchPillKey(NgCardKey key) {
    switch (key) {
      case NgCardKey.left:
        if (_canPickSource) {
          _focusSourcePill();
        } else {
          MainScreenFocusScope.of(context, listen: false)?.focusSidebar();
        }
        return true;
      case NgCardKey.down:
        _focusFirstContent();
        return true;
      case NgCardKey.up:
      case NgCardKey.right:
        return true;
      case NgCardKey.select:
        unawaited(_onSearchPressed());
        return true;
      case NgCardKey.play:
      case NgCardKey.menu:
        return false;
    }
  }

  /// The Search pill. Keith's Explore searched the active catalog source (Plex catalog, Trakt, MAL...) on its own
  /// screen; NG's global search does not look there. With a source active the pill asks which; without one it is
  /// the global search as before.
  Future<void> _onSearchPressed() async {
    final active = _explore.activeSource ?? _sources.activeSource;
    if (active == null) {
      widget.onSearch?.call();
      return;
    }
    final pick = await showNgChoiceSheet<bool>(
      context,
      title: t.common.search,
      options: [
        (true, t.explore.searchHint(source: active.displayName)),
        if (widget.onSearch != null) (false, t.ng.s3c.exploreSearch.all),
      ],
    );
    if (!mounted || pick == null) return;
    if (pick) {
      unawaited(
        Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => NgCatalogSearchScreen(
              sourceName: active.displayName,
              search: (query) async => [for (final item in await active.search(query)) item.toMediaItem()],
              onOpen: (context, item) => unawaited(widget.actions.open(context, item)),
            ),
          ),
        ),
      );
    } else {
      widget.onSearch?.call();
    }
  }

  bool _onRetryKey(NgCardKey key) {
    switch (key) {
      case NgCardKey.left:
        MainScreenFocusScope.of(context, listen: false)?.focusSidebar();
        return true;
      case NgCardKey.up:
        _focusSourcePill();
        return true;
      case NgCardKey.select:
        unawaited(_explore.load());
        return true;
      case NgCardKey.right:
        return true;
      case NgCardKey.down:
      case NgCardKey.play:
      case NgCardKey.menu:
        return false;
    }
  }

  bool _onFailedRetryKey(int index, CatalogHub hub, NgCardKey key) {
    final failed = _explore.failedHubs;
    final hubs = _explore.rowHubs;
    switch (key) {
      case NgCardKey.left:
        MainScreenFocusScope.of(context, listen: false)?.focusSidebar();
        return true;
      case NgCardKey.up:
        if (index > 0) {
          _focus?.focus(NgExploreKeys.failedRetry(failed[index - 1].id));
        } else if (hubs.isNotEmpty) {
          final last = hubs.length - 1;
          _scrollRowsTo(last);
          _focusItem(last, 0);
        } else {
          _focusSourcePill();
        }
        return true;
      case NgCardKey.down:
        if (index + 1 < failed.length) {
          _focus?.focus(NgExploreKeys.failedRetry(failed[index + 1].id));
        }
        return true;
      case NgCardKey.select:
        if (!_explore.isRetryingHub(hub.id)) {
          unawaited(_explore.retryHub(hub.id));
        }
        return true;
      case NgCardKey.right:
        return true;
      case NgCardKey.play:
      case NgCardKey.menu:
        return false;
    }
  }

  bool _onRowKey(int row, int index, NgCardKey key) {
    final hubs = _explore.rowHubs;
    if (row < 0 || row >= hubs.length) return false;
    final items = hubs[row].hub.items;
    if (index < 0 || index >= items.length) return false;
    final item = items[index];
    switch (key) {
      case NgCardKey.left:
        if (index == 0) {
          MainScreenFocusScope.of(context, listen: false)?.focusSidebar();
        } else {
          _focusItem(row, index - 1);
        }
        return true;
      case NgCardKey.right:
        if (index + 1 < items.length) {
          _focusItem(row, index + 1);
        } else if (_hasViewAll(hubs[row])) {
          _focusViewAll(row);
        }
        return true;
      case NgCardKey.up:
        if (row == 0) {
          _focusSourcePill();
        } else {
          final prev = hubs[row - 1].hub.items;
          if (prev.isNotEmpty) {
            _scrollRowsTo(row - 1);
            _focusItem(row - 1, math.min(index, prev.length - 1));
          } else {
            _focusSourcePill();
          }
        }
        return true;
      case NgCardKey.down:
        if (row + 1 < hubs.length) {
          final next = hubs[row + 1].hub.items;
          if (next.isNotEmpty) {
            _scrollRowsTo(row + 1);
            _focusItem(row + 1, math.min(index, next.length - 1));
          }
        } else if (_explore.failedHubs.isNotEmpty) {
          _scrollRowsTo(hubs.length);
          _focus?.focus(NgExploreKeys.failedRetry(_explore.failedHubs.first.id));
        }
        return true;
      case NgCardKey.select:
      case NgCardKey.play:
        unawaited(widget.actions.open(context, item));
        return true;
      case NgCardKey.menu:
        final catalogItem = item.catalogItem;
        if (catalogItem != null) {
          unawaited(widget.actions.showMenu(context, catalogItem));
          return true;
        }
        return false;
    }
  }

  // ---- Source picker (S3 dlg-03) ----

  Future<void> _openSourcePicker() async {
    if (_pickerOpen) return;
    final connected = _sources.connectedSources;
    if (connected.isEmpty) return;
    _pickerOpen = true;
    final activeId = _sources.activeSource?.id;
    final picked = await showNgOverlay<CatalogSourceId>(
      context,
      dim: NgKit.sheetDim,
      motion: NgOverlayMotion.fromRight,
      name: 'explore-source-picker',
      builder: (overlayContext) => _ExploreSourcePickerSheet(sources: connected, activeId: activeId),
    );
    _pickerOpen = false;
    if (!mounted) return;
    if (picked != null && picked != _sources.activeSource?.id) {
      unawaited(_sources.setActiveSource(picked));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusSourcePill();
    });
  }

  // ---- Build ----

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final left = tokens.contentLeft - tokens.railRestWidth;
    final activeSource = _explore.activeSource ?? _sources.activeSource;
    final sourceName = activeSource?.displayName ?? t.explore.selectSource;
    final hubs = _explore.rowHubs;
    final firstKey = hubs.isNotEmpty && hubs.first.hub.items.isNotEmpty
        ? NgExploreKeys.item(0, 0)
        : (_explore.state == ExploreLoadState.error ? NgExploreKeys.retryPill : _firstPill);

    // ASSUMED: Right inset leaves 78 dp clear of contentRightInset (126 dp from canvas right = board x 834)
    // so the top-right pills never touch SystemClock at contentRightInset.
    final pillsRight = tokens.contentRightInset + (widget.showClock ? 78.0 : 0.0);

    return Focus(
      focusNode: _pageFocus,
      canRequestFocus: false,
      skipTraversal: true,
      child: NgFocusRegion(
        regionKey: NgExploreKeys.root,
        initial: firstKey,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(top: _rowsTop, child: _body(tokens, left, sourceName)),
            Positioned(
              left: left,
              top: 20,
              right: pillsRight,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(child: _headerTitle(tokens, sourceName)),
                  const SizedBox(width: 16),
                  _pills(sourceName),
                ],
              ),
            ),
            if (widget.showClock)
              Positioned(
                top: 27,
                right: tokens.contentRightInset,
                child: SystemClock(
                  style: tokens
                      .text(13, 18, const Color(0xFFE2E8F0), weight: FontWeight.w600)
                      .copyWith(
                        shadows: const [Shadow(color: Color(0xBF000000), blurRadius: 8, offset: Offset(0, 1))],
                      ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _headerTitle(NgTokens tokens, String sourceName) => Text.rich(
    TextSpan(
      children: [
        TextSpan(text: t.explore.title, style: tokens.pageTitle),
        TextSpan(
          text: '  ${t.ng.exploreFromSource(source: sourceName)}',
          style: tokens.text(14, 32, tokens.textTertiary, weight: FontWeight.w500),
        ),
      ],
    ),
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  );

  Widget _pills(String sourceName) => NgFocusRegion(
    regionKey: NgExploreKeys.pills,
    initial: _firstPill,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (_canPickSource) ...[
          NgFocusableBuilder(
            focusKey: NgExploreKeys.sourcePill,
            onKey: _onSourcePillKey,
            builder: (context, focused) => NgPillView(
              label: sourceName,
              icon: 'swap',
              height: NgKit.topActionHeight,
              growFromRight: true,
              state: focused ? NgPartState.focus : NgPartState.rest,
            ),
          ),
          const SizedBox(width: 10),
        ],
        NgFocusableBuilder(
          focusKey: NgExploreKeys.searchPill,
          onKey: _onSearchPillKey,
          builder: (context, focused) => NgPillView(
            label: t.explore.searchHint(source: sourceName),
            icon: 'search',
            height: NgKit.topActionHeight,
            growFromRight: true,
            state: focused ? NgPartState.focus : NgPartState.rest,
          ),
        ),
      ],
    ),
  );

  Widget _body(NgTokens tokens, double left, String sourceName) {
    final hubs = _explore.rowHubs;
    final failed = _explore.failedHubs;

    if (_explore.isLoading && hubs.isEmpty) {
      return _ExploreLoadingPlaceholder(left: left);
    }

    if (_explore.state == ExploreLoadState.error && hubs.isEmpty) {
      return _centeredState(
        left: left,
        child: NgStateBlock(
          icon: 'alert',
          kind: NgStateKind.error,
          title: _explore.errorMessage ?? t.ng.loadFailed,
          actions: [
            NgFocusableBuilder(
              focusKey: NgExploreKeys.retryPill,
              onKey: _onRetryKey,
              builder: (context, focused) =>
                  NgPillView(label: t.ng.s3c.detail.tryAgain, state: focused ? NgPartState.focus : NgPartState.rest),
            ),
          ],
        ),
      );
    }

    if (hubs.isEmpty && failed.isEmpty) {
      return _centeredState(
        left: left,
        child: NgStateBlock(
          icon: 'compass',
          kind: NgStateKind.empty,
          title: t.explore.emptyTitle,
          body: t.explore.emptyMessage(source: sourceName),
        ),
      );
    }

    final size = tokens.posterSize;
    final numberFormat = NumberFormat.decimalPattern(Localizations.maybeLocaleOf(context)?.toLanguageTag());
    final totalCount = hubs.length + failed.length;

    return NgFocusRegion(
      regionKey: NgExploreKeys.rows,
      initial: hubs.isNotEmpty && hubs.first.hub.items.isNotEmpty ? NgExploreKeys.item(0, 0) : null,
      child: LayoutBuilder(
        builder: (context, box) => ListView.builder(
          controller: _rowsScroll,
          physics: PlatformDetector.isDesktopOS() ? null : const NeverScrollableScrollPhysics(),
          clipBehavior: Clip.hardEdge,
          // Room under the last row for it to scroll up to the same place as every other (Nick 12-12).
          padding: EdgeInsets.only(bottom: math.max(72, box.maxHeight - _rowPitch)),
          itemExtentBuilder: (index, _) => index == totalCount ? _footnoteExtent : _rowPitch,
          itemCount: totalCount + 1,
          itemBuilder: (context, index) {
            if (index == totalCount) {
              // What a badge means, at the end of the list with room of its own (not under the next row's title).
              return Padding(
                padding: EdgeInsets.only(left: left + NgObsidian.leadInset, right: tokens.contentRightInset, top: 28),
                child: Text(
                  t.ng.exploreServerNote,
                  key: const ValueKey('ng-explore-footnote'),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: tokens.text(12, 16, tokens.textSecondary, weight: FontWeight.w500),
                ),
              );
            }
            if (index >= hubs.length) {
              final failIndex = index - hubs.length;
              return _failedRow(tokens, left, failIndex, failed[failIndex]);
            }
            final rowHub = hubs[index];
            final hub = rowHub.hub;
            final count = rowHub.totalResults;
            return NgFocusRegion(
              regionKey: NgExploreKeys.row(index),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: EdgeInsets.only(left: left, right: tokens.contentRightInset),
                    child: SizedBox(
                      height: 26,
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(text: hub.title, style: tokens.rowTitle),
                            if (count != null && count > 0)
                              TextSpan(
                                text: '  ${numberFormat.format(count)}',
                                style: tokens.text(14, 24, tokens.textTertiary, weight: FontWeight.w500),
                              ),
                          ],
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(height: NgRowPitch.titleGap),
                  Expanded(
                    child: NgDimRow(
                      child: ListView.separated(
                        controller: _rowScrollFor(index),
                        scrollDirection: Axis.horizontal,
                        physics: PlatformDetector.isDesktopOS() ? null : const NeverScrollableScrollPhysics(),
                        clipBehavior: Clip.none,
                        padding: EdgeInsets.only(
                          left: left + NgObsidian.leadInset,
                          right: tokens.contentRightInset + size.width,
                        ),
                        itemCount: hub.items.length + (_hasViewAll(rowHub) ? 1 : 0),
                        separatorBuilder: (context, _) => SizedBox(width: tokens.cardGap),
                        itemBuilder: (context, itemIndex) {
                          if (itemIndex >= hub.items.length) return _viewAllTile(index, size);
                          final item = hub.items[itemIndex];
                          return _buildPosterCard(tokens, index, itemIndex, item, size);
                        },
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  // ---- View all (5.12) ----

  /// Keith's own filter source for a row (same rules as `ExploreScreen._filterSourceFor`).
  HubFilterSource? _filterSourceFor(ExploreRowHub rowHub) {
    final source = _explore.activeSource;
    if (rowHub.row case final row?) {
      if (source is! CatalogRowFilters) return null;
      final filtering = source as CatalogRowFilters;
      return HubFilterSource(
        loadFilters: () => filtering.fetchRowFilters(row),
        loadFilterValues: filtering.fetchRowFilterValues,
        loadItems: (filters) => _explore.loadAllForFilteredRow(row, filters),
      );
    }
    final hubId = rowHub.providerHubId;
    final hub = rowHub.providerHub;
    if (hubId == null || hub == null || source is! CatalogHubFiltersSource || hub.filters.isEmpty) return null;
    final filtering = source as CatalogHubFiltersSource;
    return HubFilterSource(
      loadFilters: () => filtering.fetchHubFilters(hubId),
      loadFilterValues: (filter) => filtering.fetchHubFilterValues(hubId, filter),
      loadItems: (filters) => _explore.loadAllForFilteredHub(rowHub, filters),
      initialFilters: hub.initialFilters,
      canLoadInitially: !hub.requiresFilterInput,
      initialHint: hub.requiresFilterInput ? t.streaming.catalogFiltersRequired : null,
    );
  }

  bool _hasViewAll(ExploreRowHub rowHub) => rowHub.hub.more || _filterSourceFor(rowHub) != null;

  /// OK on "View all": Keith's full-hub page (his filters, paging and watchlist filters), unchanged.
  void _openViewAll(int row) {
    final hubs = _explore.rowHubs;
    if (row < 0 || row >= hubs.length) return;
    final rowHub = hubs[row];
    unawaited(
      widget.actions
          .openHub(
            context,
            hub: rowHub.hub,
            loadItems: rowHub.hub.more ? () => _explore.loadAllForHub(rowHub) : null,
            filterSource: _filterSourceFor(rowHub),
            totalResults: rowHub.totalResults,
          )
          .whenComplete(() {
            // Back returns to the tile.
            if (mounted) _focus?.focus(NgExploreKeys.viewAll(row));
          }),
    );
  }

  void _focusViewAll(int row) {
    _pendingInitialFocus = false;
    final tokens = NgTokens.of(context);
    final controller = _rowScrolls[row];
    final count = _explore.rowHubs[row].hub.items.length;
    if (controller != null && controller.hasClients) {
      final pitch = tokens.posterSize.width + tokens.cardGap;
      final lastStop = (controller.position.maxScrollExtent - tokens.posterSize.width).clamp(0.0, double.infinity);
      unawaited(
        controller.animateTo(
          (count * pitch).clamp(0.0, lastStop),
          duration: tokens.rowScroll,
          curve: Curves.easeOutCubic,
        ),
      );
    }
    _focus?.focus(NgExploreKeys.viewAll(row));
  }

  bool _onViewAllKey(int row, NgCardKey key) {
    final hubs = _explore.rowHubs;
    if (row < 0 || row >= hubs.length) return false;
    switch (key) {
      case NgCardKey.left:
        final count = hubs[row].hub.items.length;
        if (count > 0) {
          _focusItem(row, count - 1);
        } else {
          MainScreenFocusScope.of(context, listen: false)?.focusSidebar();
        }
        return true;
      case NgCardKey.right:
        return true;
      case NgCardKey.up:
        if (row == 0) {
          _focusSourcePill();
        } else {
          final prev = hubs[row - 1].hub.items;
          if (prev.isNotEmpty) {
            _scrollRowsTo(row - 1);
            _focusItem(row - 1, prev.length - 1);
          } else {
            _focusSourcePill();
          }
        }
        return true;
      case NgCardKey.down:
        if (row + 1 < hubs.length) {
          final next = hubs[row + 1].hub.items;
          if (next.isNotEmpty) {
            _scrollRowsTo(row + 1);
            _focusItem(row + 1, next.length - 1);
          }
        } else if (_explore.failedHubs.isNotEmpty) {
          _scrollRowsTo(hubs.length);
          _focus?.focus(NgExploreKeys.failedRetry(_explore.failedHubs.first.id));
        }
        return true;
      case NgCardKey.select:
        _openViewAll(row);
        return true;
      case NgCardKey.play:
      case NgCardKey.menu:
        return true;
    }
  }

  Widget _viewAllTile(int row, Size size) {
    return Align(
      alignment: Alignment.topLeft,
      child: NgLabelTile(
        key: ValueKey('ng-explore-view-all-$row'),
        focusKey: NgExploreKeys.viewAll(row),
        size: size,
        onKey: (key) => _onViewAllKey(row, key),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const AppIcon(Symbols.arrow_forward_rounded, size: 28),
            const SizedBox(height: 8),
            Text(t.ng.s3c.viewAll, maxLines: 1, overflow: TextOverflow.ellipsis),
          ],
        ),
      ),
    );
  }

  Widget _buildPosterCard(NgTokens tokens, int rowIndex, int itemIndex, MediaItem item, Size size) {
    final catalogItem = item.catalogItem;
    final serverState = catalogItem?.serverState;
    // ASSUMED: 4K availability reuses NgHomeCard's native 4K chip via NgTitleFormat; non-4K/partial
    // server availability draws an NgQualityBadges chip inside poster artwork so it still reads as on server.
    final is4kOnServer = serverState?.availability4k == CatalogAvailability.available;
    final isOtherOnServer =
        !is4kOnServer &&
        serverState != null &&
        (serverState.availability == CatalogAvailability.available ||
            serverState.availability == CatalogAvailability.partiallyAvailable ||
            (serverState.availableSeasons != null && serverState.availableSeasons! > 0));

    final injectedArt = widget.actions.artworkFor(item);
    Widget? effectiveArt = injectedArt;
    if (isOtherOnServer) {
      effectiveArt = Stack(
        fit: StackFit.expand,
        children: [
          injectedArt ??
              OptimizedMediaImage.poster(
                client: null,
                imagePath: item.posterThumb(),
                width: size.width,
                height: size.height,
              ),
          Positioned(right: 5, bottom: 5, child: NgQualityBadges(labels: [t.ng.exploreOnServer])),
        ],
      );
    }

    return NgHomeCard(
      item: item,
      shape: HomeCardShape.poster,
      format: is4kOnServer ? const NgTitleFormat(best: NgCopyFormat(resolution: NgResolution.uhd), copies: 1) : null,
      artwork: effectiveArt,
      focusKey: NgExploreKeys.item(rowIndex, itemIndex),
      onKey: (key) => _onRowKey(rowIndex, itemIndex, key),
    );
  }

  Widget _failedRow(NgTokens tokens, double left, int failIndex, CatalogHub hub) {
    final retrying = _explore.isRetryingHub(hub.id);
    return Padding(
      padding: EdgeInsets.only(left: left, right: tokens.contentRightInset),
      child: Align(
        alignment: Alignment.centerLeft,
        child: NgInlineErrorBar(
          text: '${hub.title}: ${hub.errorMessage ?? t.explore.mdblistShelves.loadFailed}',
          action: NgFocusableBuilder(
            focusKey: NgExploreKeys.failedRetry(hub.id),
            onKey: (key) => _onFailedRetryKey(failIndex, hub, key),
            builder: (context, focused) => NgPillView(
              label: retrying ? t.common.loading : t.common.retry,
              small: true,
              busy: retrying,
              state: focused ? NgPartState.focus : NgPartState.rest,
            ),
          ),
        ),
      ),
    );
  }

  Widget _centeredState({required double left, required Widget child}) => Padding(
    padding: EdgeInsets.only(left: left, right: NgTokens.of(context).contentRightInset),
    child: Center(child: child),
  );
}

class _ExploreSourcePickerSheet extends StatelessWidget {
  const _ExploreSourcePickerSheet({required this.sources, required this.activeId});

  final List<CatalogSource> sources;
  final CatalogSourceId? activeId;

  @override
  Widget build(BuildContext context) {
    // S3 dlg-03: 300-wide right-hand picker sheet, small rows, Back closes.
    return NgSheetFrame(
      title: t.explore.selectSource,
      width: 300,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (_, event) {
          if (event.logicalKey == LogicalKeyboardKey.arrowLeft || event.logicalKey == LogicalKeyboardKey.arrowRight) {
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: FocusTraversalGroup(
          policy: OrderedTraversalPolicy(),
          child: NgSheetList(
            children: [
              for (var i = 0; i < sources.length; i++)
                NgChoiceRow(
                  label: sources[i].displayName,
                  chosen: sources[i].id == activeId,
                  autofocus: sources[i].id == activeId || (activeId == null && i == 0),
                  onPressed: () => Navigator.of(context).pop(sources[i].id),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExploreLoadingPlaceholder extends StatelessWidget {
  const _ExploreLoadingPlaceholder({required this.left});

  final double left;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final size = tokens.posterSize;
    return Padding(
      padding: EdgeInsets.only(left: left),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var r = 0; r < 2; r++) ...[
            if (r > 0) const SizedBox(height: 30),
            const NgSkeleton.text(width: 140),
            const SizedBox(height: 12),
            Row(
              children: [
                for (var c = 0; c < 6; c++) ...[
                  if (c > 0) SizedBox(width: tokens.cardGap),
                  NgSkeleton(width: size.width, height: size.height, radius: tokens.posterRadius),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}
