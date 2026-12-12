import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../discovery/discovery_choice.dart';
import '../../../discovery/discovery_store.dart';
import '../../../i18n/presentation_formats.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_backend.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../profiles/active_profile_provider.dart';
import '../../../screens/discovery/find_next_screen.dart';
import '../../core/detail/ng_versions.dart';
import '../../core/media/ng_format.dart';
import '../../../utils/media_image_helper.dart';
import '../../core/memory/ng_memory_store.dart';
import '../debug/ng_legacy_detector.dart';
import '../detail/ng_detail_backdrop.dart';
import '../detail/ng_detail_parts.dart';
import '../detail/ng_movie_page.dart';
import '../focus/ng_back_ladder.dart';
import '../focus/ng_focus_controller.dart';
import '../focus/ng_focus_key.dart';
import '../focus/ng_focus_region.dart';
import '../focus/ng_focus_scope.dart';
import '../home/ng_captions.dart';
import '../home/ng_home_cards.dart' show NgCardKey;
import '../kit/ng_buttons.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_progress.dart';
import '../kit/ng_states.dart';
import '../library/ng_library_grid.dart';
import '../onboarding/ng_onb_page.dart';
import '../parts/ng_art.dart';
import '../parts/ng_fit_lines.dart';
import '../parts/ng_logo_glow.dart';
import '../theme/ng_tokens.dart';

/// Focus keys of the NG TV Find Your Next screen (`hb-01`).
abstract final class NgFindNextKeys {
  static final NgFocusKey root = NgFocusKey('find-next');
  static final NgFocusKey mainRegion = root.child('main');
  static final NgFocusKey open = root.child('open');
  static final NgFocusKey save = root.child('save');
  static final NgFocusKey skip = root.child('skip');
  static final NgFocusKey hide = root.child('hide');
  static final NgFocusKey saved = root.child('saved');
  static final NgFocusKey history = root.child('history');
  static final NgFocusKey tune = root.child('tune');
  static final NgFocusKey emptyAction = root.child('empty-action');
}

/// Optional data and action delegate for [NgFindNextScreen] (primarily for widget tests with fake decks).
///
/// When omitted, [NgFindNextScreen] uses [FindNextLegacySessionMixin] directly against the live discovery stores,
/// providers, and legacy sub-screens.
abstract class NgFindNextDelegate extends ChangeNotifier {
  bool get loading;
  bool get committing;
  bool get hasActiveFilters;
  List<DiscoveryChoice> get deck;
  int get savedCount;
  bool get canUndoLastSkip;
  bool get noMatches;
  bool get allSeen;

  Future<void> load({bool fresh = false});
  Future<void> openPick(DiscoveryChoice choice);
  Future<void> savePick(DiscoveryChoice choice);
  Future<void> skipPick(DiscoveryChoice choice);
  Future<void> hidePick(DiscoveryChoice choice);
  Future<bool> undoLastSkip();
  Future<void> clearFilters();
  Future<void> openSaved(BuildContext context);
  Future<void> openHistory(BuildContext context);
  Future<void> openTune(BuildContext context);

  String? serverNameFor(BuildContext context, DiscoveryChoice choice) => choice.mediaItem?.serverName;
}

/// NG TV Find Your Next screen (`_ref/hb-01-find-next.png`, `_ref/S3-SPEC.md` §7.2 `hb-01`).
class NgFindNextScreen extends StatefulWidget {
  const NgFindNextScreen({super.key, this.libraryGlobalKey, this.includeCatalog = false, this.delegate});

  final String? libraryGlobalKey;
  final bool includeCatalog;
  final NgFindNextDelegate? delegate;

  @override
  State<NgFindNextScreen> createState() => _NgFindNextScreenState();
}

abstract final class _Layout {
  static const double titleTop = 56;
  static const double metaTop = 140;
  static const double synopsisTop = 166;
  static const int synopsisLines = 2;
  static const double reasonTop = 226;
  static const double actionsTop = 262;
  static const double subPillsTop = 350;
  static const double openWidth = 184;
  static const double openHeight = 56;
  static const double hintBottomOffset = 46;
  static const double headerClockReserve = 96;

  /// The board is laid out for 540 dp of height; on a taller page the block grows and sits lower so the page uses its
  /// full height instead of leaving the bottom third empty (the hints stay at the bottom, the label and clock at the top).
  static double _scale(Size size) => (size.height / 540).clamp(1.0, 1.5);

  static double y(Size size, double design) {
    final s = _scale(size);
    final spare = size.height - hintBottomOffset - 27 - s * (subPillsTop + 34);
    return design * s + (spare > 0 ? spare * 0.4 : 0);
  }
}

class _NgFindNextScreenState extends State<NgFindNextScreen> with FindNextLegacySessionMixin<NgFindNextScreen> {
  final NgRouteMemory _focusMemory = NgRouteMemory();
  NgFocusController? _ownedFocus;
  NgBackLadder? _ownedLadder;
  NgBackLadder? _boundLadder;
  final List<VoidCallback> _removeBackSteps = [];

  int _cursor = 0;
  bool _canUndoSessionSkip = false;
  bool _hadDeck = false;
  NgFocusKey _lastMainKey = NgFindNextKeys.open;

  @override
  String? get sessionLibraryGlobalKey => widget.libraryGlobalKey;

  @override
  bool get sessionIncludeCatalog => widget.includeCatalog;

  @override
  bool get sessionAutoLoad => widget.delegate == null;

  @override
  void initState() {
    super.initState();
    widget.delegate?.addListener(_onDelegateChanged);
    final initialDeck = widget.delegate?.deck ?? const <DiscoveryChoice>[];
    _hadDeck = !(widget.delegate?.loading ?? true) && initialDeck.isNotEmpty;
    if (widget.delegate != null && !widget.delegate!.loading) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (_focus?.focusedKey == null) {
          _focusKey(initialDeck.isNotEmpty ? NgFindNextKeys.open : NgFindNextKeys.emptyAction);
        }
      });
    }
  }

  @override
  void didUpdateWidget(NgFindNextScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(widget.delegate, oldWidget.delegate)) {
      oldWidget.delegate?.removeListener(_onDelegateChanged);
      widget.delegate?.addListener(_onDelegateChanged);
      _cursor = 0;
      _syncDeckState(resetCursor: true);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (NgFocusScope.maybeOf(context) == null) {
      _ownedFocus ??= NgFocusController(memory: _focusMemory);
    }
    if (NgBackLadderScope.maybeOf(context) == null) {
      _ownedLadder ??= NgBackLadder(onExit: _leave);
    } else {
      _bindBackLadder(NgBackLadderScope.maybeOf(context));
    }
  }

  @override
  void dispose() {
    widget.delegate?.removeListener(_onDelegateChanged);
    _clearBackSteps();
    _ownedFocus?.dispose();
    super.dispose();
  }

  void _onDelegateChanged() {
    if (!mounted) return;
    setState(() => _syncDeckState());
  }

  @override
  void onSessionUpdated({String? focusChoiceId, bool resetCursor = false}) {
    if (!mounted || widget.delegate != null) return;
    setState(() => _syncDeckState(focusChoiceId: focusChoiceId, resetCursor: resetCursor));
  }

  void _clearBackSteps() {
    for (final remove in _removeBackSteps) {
      remove();
    }
    _removeBackSteps.clear();
    _boundLadder = null;
  }

  void _bindBackLadder(NgBackLadder? ladder) {
    if (ladder == null || identical(ladder, _boundLadder)) return;
    _clearBackSteps();
    _boundLadder = ladder;
    _removeBackSteps
      ..add(
        ladder.add(
          NgBackStep(
            rung: NgBackRung.leaveMode,
            isActive: () => _canUndoBack,
            run: () => unawaited(_undoLastSkip()),
            debugLabel: 'find-next undo last skip',
          ),
        ),
      )
      ..add(
        ladder.add(
          NgBackStep(
            rung: NgBackRung.popRoute,
            isActive: () => mounted && Navigator.of(context).canPop(),
            run: _leave,
            debugLabel: 'find-next leave route',
          ),
        ),
      );
  }

  bool get _loadingState => widget.delegate?.loading ?? sessionLoading;
  bool get _committingState => widget.delegate?.committing ?? sessionCommitting;
  bool get _hasFiltersState => widget.delegate?.hasActiveFilters ?? sessionHasActiveFilters;
  int get _savedCountState => widget.delegate?.savedCount ?? sessionSavedChoices.length;
  bool get _noMatchesState => widget.delegate?.noMatches ?? sessionMatchesEmpty;
  bool get _allSeenState => widget.delegate?.allSeen ?? sessionAllSeen;

  bool get _canUndoBack {
    final delegate = widget.delegate;
    if (delegate != null) return delegate.canUndoLastSkip;
    return _canUndoSessionSkip && sessionCanUndoLastSkip;
  }

  List<DiscoveryChoice> _deckFor(BuildContext context) {
    final delegate = widget.delegate;
    if (delegate != null) return delegate.deck;
    final activeId = context.read<ActiveProfileProvider?>()?.active?.id;
    final ownerId = sessionOwnerProfileId;
    if (ownerId != null && activeId != ownerId) return const [];
    return sessionEligibleChoices;
  }

  List<DiscoveryChoice> _rawDeck() => widget.delegate?.deck ?? sessionEligibleChoices;

  void _syncDeckState({String? focusChoiceId, bool resetCursor = false}) {
    final deck = _rawDeck();
    if (resetCursor) {
      _cursor = 0;
    } else if (focusChoiceId != null) {
      final index = deck.indexWhere((choice) => choice.id == focusChoiceId);
      if (index >= 0) _cursor = index;
    }
    if (deck.isEmpty) {
      _cursor = 0;
    } else if (_cursor >= deck.length) {
      _cursor = deck.length - 1;
    } else if (_cursor < 0) {
      _cursor = 0;
    }

    final hasDeckNow = !_loadingState && deck.isNotEmpty;
    if (hasDeckNow && !_hadDeck) {
      _lastMainKey = NgFindNextKeys.open;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _focusKey(NgFindNextKeys.open);
      });
    } else if (!hasDeckNow && _hadDeck && !_loadingState) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _focusKey(NgFindNextKeys.emptyAction);
      });
    }
    _hadDeck = hasDeckNow;
  }

  NgFocusController? get _focus => _ownedFocus ?? NgFocusScope.maybeOf(context);

  void _focusKey(NgFocusKey key) {
    _focus?.focus(key);
  }

  void _leave() {
    if (!mounted) return;
    final navigator = Navigator.of(context);
    if (navigator.canPop()) navigator.pop();
  }

  Future<void> _openCurrent(DiscoveryChoice choice) async {
    if (_committingState) return;
    final delegate = widget.delegate;
    if (delegate != null) {
      await delegate.openPick(choice);
      return;
    }
    await sessionOpenChoice(choice);
  }

  Future<void> _saveCurrent(DiscoveryChoice choice) async {
    if (_committingState) return;
    final delegate = widget.delegate;
    if (delegate != null) {
      await delegate.savePick(choice);
      return;
    }
    _canUndoSessionSkip = false;
    await sessionDecide(DiscoveryDecisionAction.save, choiceOverride: choice);
  }

  Future<void> _skipCurrent(DiscoveryChoice choice) async {
    if (_committingState) return;
    final delegate = widget.delegate;
    if (delegate != null) {
      await delegate.skipPick(choice);
      return;
    }
    final beforeCount = sessionDiscoveryState.history.length;
    await sessionDecide(DiscoveryDecisionAction.notNow, choiceOverride: choice);
    if (mounted && sessionDiscoveryState.history.length > beforeCount && sessionCanUndoLastSkip) {
      setState(() => _canUndoSessionSkip = true);
    }
  }

  Future<void> _hideCurrent(DiscoveryChoice choice) async {
    if (_committingState) return;
    final delegate = widget.delegate;
    if (delegate != null) {
      await delegate.hidePick(choice);
      return;
    }
    _canUndoSessionSkip = false;
    await sessionHideFromDiscovery(choice);
  }

  Future<void> _undoLastSkip() async {
    if (_committingState || !_canUndoBack) return;
    final delegate = widget.delegate;
    if (delegate != null) {
      await delegate.undoLastSkip();
      return;
    }
    final undone = await sessionUndo();
    if (mounted && undone) {
      setState(() => _canUndoSessionSkip = false);
    }
  }

  Future<void> _handleEmptyAction() async {
    if (_loadingState) return;
    final delegate = widget.delegate;
    if (_noMatchesState && _hasFiltersState) {
      if (delegate != null) {
        await delegate.clearFilters();
      } else {
        sessionClearFilters();
      }
      return;
    }
    if (delegate != null) {
      await delegate.load(fresh: true);
    } else {
      _canUndoSessionSkip = false;
      await sessionLoad(fresh: true);
    }
  }

  Future<void> _openSavedScreen() async {
    final delegate = widget.delegate;
    if (delegate != null) {
      await delegate.openSaved(context);
      return;
    }
    await sessionOpenSaved();
  }

  Future<void> _openHistoryScreen() async {
    final delegate = widget.delegate;
    if (delegate != null) {
      await delegate.openHistory(context);
      return;
    }
    await sessionOpenHistory();
  }

  Future<void> _openTuneScreen() async {
    final delegate = widget.delegate;
    if (delegate != null) {
      await delegate.openTune(context);
      return;
    }
    // ASSUMED: Opens legacy Filters modal, which also contains Taste controls and AI ranking.
    await sessionOpenTune();
  }

  void _turnPrevious() {
    if (_cursor <= 0) return;
    setState(() => _cursor--);
  }

  void _turnNext(int total) {
    if (_cursor >= total - 1) return;
    setState(() => _cursor++);
  }

  bool _handleMainRowKey(
    NgFocusKey key,
    NgCardKey cardKey,
    DiscoveryChoice choice,
    int total,
    VoidCallback onActivate,
  ) => switch (cardKey) {
    NgCardKey.select || NgCardKey.play => () {
      onActivate();
      return true;
    }(),
    NgCardKey.left => () {
      if (key == NgFindNextKeys.open) {
        _turnPrevious();
      } else if (key == NgFindNextKeys.save) {
        _focusKey(NgFindNextKeys.open);
      } else if (key == NgFindNextKeys.skip) {
        _focusKey(NgFindNextKeys.save);
      } else if (key == NgFindNextKeys.hide) {
        _focusKey(NgFindNextKeys.skip);
      }
      return true;
    }(),
    NgCardKey.right => () {
      if (key == NgFindNextKeys.open) {
        _focusKey(NgFindNextKeys.save);
      } else if (key == NgFindNextKeys.save) {
        _focusKey(NgFindNextKeys.skip);
      } else if (key == NgFindNextKeys.skip) {
        _focusKey(NgFindNextKeys.hide);
      } else if (key == NgFindNextKeys.hide) {
        // ASSUMED: Keep focus on the right edge pill when advancing picks so repeated Right browses further.
        _turnNext(total);
      }
      return true;
    }(),
    NgCardKey.down => () {
      _lastMainKey = key;
      _focusKey(NgFindNextKeys.saved);
      return true;
    }(),
    NgCardKey.up || NgCardKey.menu => true,
  };

  bool _handleSubPillKey(
    NgFocusKey key,
    NgCardKey cardKey, {
    required bool hasDeck,
    required VoidCallback onActivate,
  }) => switch (cardKey) {
    NgCardKey.select || NgCardKey.play => () {
      onActivate();
      return true;
    }(),
    NgCardKey.left => () {
      if (key == NgFindNextKeys.history) {
        _focusKey(NgFindNextKeys.saved);
      } else if (key == NgFindNextKeys.tune) {
        _focusKey(NgFindNextKeys.history);
      }
      return true;
    }(),
    NgCardKey.right => () {
      if (key == NgFindNextKeys.saved) {
        _focusKey(NgFindNextKeys.history);
      } else if (key == NgFindNextKeys.history) {
        _focusKey(NgFindNextKeys.tune);
      }
      return true;
    }(),
    NgCardKey.up => () {
      _focusKey(hasDeck ? _lastMainKey : NgFindNextKeys.emptyAction);
      return true;
    }(),
    NgCardKey.down || NgCardKey.menu => true,
  };

  bool _handleEmptyActionKey(NgCardKey cardKey) => switch (cardKey) {
    NgCardKey.select || NgCardKey.play => () {
      unawaited(_handleEmptyAction());
      return true;
    }(),
    NgCardKey.down => () {
      _focusKey(NgFindNextKeys.saved);
      return true;
    }(),
    _ => true,
  };

  @override
  Widget build(BuildContext context) {
    if (widget.delegate == null) {
      context.watch<ActiveProfileProvider>();
    }
    Widget content = Builder(
      builder: (innerContext) {
        final ladder = NgBackLadderScope.maybeOf(innerContext);
        _bindBackLadder(ladder);
        return NgSurface(
          name: 'find-next',
          child: PopScope<void>(
            canPop: !_canUndoBack,
            onPopInvokedWithResult: (didPop, _) {
              if (!didPop && _canUndoBack) {
                unawaited(_undoLastSkip());
              }
            },
            child: LayoutBuilder(builder: (layoutContext, constraints) => _page(layoutContext, constraints.biggest)),
          ),
        );
      },
    );

    if (NgBackLadderScope.maybeOf(context) == null && _ownedLadder != null) {
      content = NgBackLadderScope(ladder: _ownedLadder!, child: content);
    }
    if (NgFocusScope.maybeOf(context) == null && _ownedFocus != null) {
      content = NgFocusScope(memory: _focusMemory, controller: _ownedFocus, child: content);
    }
    return content;
  }

  Widget _page(BuildContext context, Size size) {
    final tokens = NgTokens.of(context);
    final deck = _deckFor(context);
    final loading = _loadingState;
    final activeIndex = deck.isEmpty ? 0 : _cursor.clamp(0, deck.length - 1).toInt();
    final current = !loading && deck.isNotEmpty ? deck[activeIndex] : null;
    final savedCount = _savedCountState;

    final headerText = current != null
        ? '${t.discover.findNext.title}${NgCaptions.separator}${t.ng.findNextPickOf(index: activeIndex + 1, count: deck.length)}'
        : t.discover.findNext.title;

    return ColoredBox(
      color: tokens.base,
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.hardEdge,
        children: [
          if (current != null) NgDetailBackdrop(item: _backdropItem(current), size: size),
          Positioned(
            key: const ValueKey('find-next-label'),
            left: NgMovieLayout.hubLeft,
            top: NgKit.safeTop,
            right: NgMovieLayout.right + _Layout.headerClockReserve,
            child: Text(
              headerText,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w500, tabular: true),
            ),
          ),
          Positioned(
            key: const ValueKey('find-next-clock'),
            right: NgMovieLayout.right,
            top: NgKit.safeTop,
            child: const NgClock(),
          ),
          if (loading)
            const Positioned.fill(child: Center(child: NgSpinner(size: 44)))
          else if (current == null)
            Positioned.fill(
              child: NgFocusRegion(
                regionKey: NgFindNextKeys.mainRegion,
                initial: NgFindNextKeys.emptyAction,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    Positioned(
                      left: NgMovieLayout.hubLeft,
                      top: _Layout.y(size, _Layout.metaTop),
                      right: NgMovieLayout.right,
                      child: Align(alignment: Alignment.topLeft, child: _emptyStateBlock()),
                    ),
                    Positioned(
                      key: const ValueKey('find-next-subpills'),
                      left: NgMovieLayout.hubLeft,
                      top: _Layout.y(size, _Layout.subPillsTop),
                      child: _subPillsRow(savedCount: savedCount, hasDeck: false),
                    ),
                  ],
                ),
              ),
            )
          else
            Positioned.fill(
              child: NgFocusRegion(
                regionKey: NgFindNextKeys.mainRegion,
                initial: NgFindNextKeys.open,
                child: Stack(
                  fit: StackFit.expand,
                  children: _pickContent(context, size, tokens, current, deck.length, savedCount),
                ),
              ),
            ),
          Positioned(
            key: const ValueKey('find-next-hints'),
            left: NgMovieLayout.hubLeft,
            top: size.height - _Layout.hintBottomOffset,
            child: NgKeyHints([
              (t.ng.findNextHintLeftRight, t.ng.findNextHintTurnDeck),
              (t.ng.s3.kit.keyBack, t.ng.findNextHintUndo),
            ]),
          ),
        ],
      ),
    );
  }

  List<Widget> _pickContent(
    BuildContext context,
    Size size,
    NgTokens tokens,
    DiscoveryChoice choice,
    int totalPicks,
    int savedCount,
  ) {
    final reasonText = choice.reason.isNotEmpty ? choice.reason : choice.subtitle;
    final summaryText = isolateDisplayText(choice.summary);
    return [
      Positioned(
        key: const ValueKey('find-next-title'),
        left: NgMovieLayout.hubLeft,
        top: _Layout.y(size, _Layout.titleTop),
        height: _Layout.y(size, _Layout.metaTop) - 12 - _Layout.y(size, _Layout.titleTop),
        width: math.min(NgMovieLayout.titleWidth, size.width - 2 * NgMovieLayout.hubLeft),
        child: Align(alignment: Alignment.bottomLeft, child: _titleArt(context, tokens, choice)),
      ),
      Positioned(
        key: const ValueKey('find-next-meta'),
        left: NgMovieLayout.hubLeft,
        top: _Layout.y(size, _Layout.metaTop),
        right: NgMovieLayout.right,
        child: Align(
          alignment: Alignment.centerLeft,
          child: NgFactsLine(_facts(context, choice), trailing: _metaTags(choice)),
        ),
      ),
      if (summaryText.isNotEmpty)
        Positioned(
          key: const ValueKey('find-next-synopsis'),
          left: NgMovieLayout.hubLeft,
          top: _Layout.y(size, _Layout.synopsisTop),
          width: NgMovieLayout.synopsisWidth,
          child: NgFitLines(summaryText, maxLines: _Layout.synopsisLines, style: NgKit.text(14, 20, tokens.textBody)),
        ),
      if (reasonText.isNotEmpty)
        Positioned(
          key: const ValueKey('find-next-reason'),
          left: NgMovieLayout.hubLeft,
          top: _Layout.y(size, _Layout.reasonTop),
          right: NgMovieLayout.right,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              NgGlyph('star', size: 15, color: tokens.textSecondary),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  isolateDisplayText(reasonText),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NgKit.text(13, 18, tokens.textBody, weight: FontWeight.w500),
                ),
              ),
            ],
          ),
        ),
      Positioned(
        key: const ValueKey('find-next-actions'),
        left: NgMovieLayout.hubLeft,
        top: _Layout.y(size, _Layout.actionsTop),
        child: _actionRow(context, tokens, choice, totalPicks),
      ),
      Positioned(
        key: const ValueKey('find-next-subpills'),
        left: NgMovieLayout.hubLeft,
        top: _Layout.y(size, _Layout.subPillsTop),
        child: _subPillsRow(savedCount: savedCount, hasDeck: true),
      ),
    ];
  }

  Widget _actionRow(BuildContext context, NgTokens tokens, DiscoveryChoice choice, int totalPicks) {
    final disabled = _committingState;
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        NgFocusableBuilder(
          focusKey: NgFindNextKeys.open,
          onKey: (key) =>
              _handleMainRowKey(NgFindNextKeys.open, key, choice, totalPicks, () => unawaited(_openCurrent(choice))),
          builder: (_, focused) => NgPlayTileView(
            key: const ValueKey('ng-find-next-open'),
            title: t.ng.findNextOpen,
            subtitle: _openSubtitle(context, choice),
            underlay: ngDetailUnderlay,
            roomy: true,
            width: _Layout.openWidth,
            height: _Layout.openHeight,
            focusScale: ngTileFocusScale(_Layout.openWidth, tokens.focus.buttonScale, gap: ngPillGap),
            state: _partState(focused, disabled: disabled),
          ),
        ),
        const SizedBox(width: ngPillGap),
        _mainPill(
          focusKey: NgFindNextKeys.save,
          widgetKey: const ValueKey('ng-find-next-save'),
          label: t.ng.findNextSaveForLater,
          icon: 'plus',
          choice: choice,
          totalPicks: totalPicks,
          disabled: disabled,
          onActivate: () => unawaited(_saveCurrent(choice)),
        ),
        const SizedBox(width: ngPillGap),
        _mainPill(
          focusKey: NgFindNextKeys.skip,
          widgetKey: const ValueKey('ng-find-next-skip'),
          label: t.ng.findNextShowMeAnother,
          icon: 'next',
          choice: choice,
          totalPicks: totalPicks,
          disabled: disabled,
          onActivate: () => unawaited(_skipCurrent(choice)),
        ),
        const SizedBox(width: ngPillGap),
        _mainPill(
          focusKey: NgFindNextKeys.hide,
          widgetKey: const ValueKey('ng-find-next-hide'),
          label: t.ng.findNextDontSuggest,
          icon: 'x',
          choice: choice,
          totalPicks: totalPicks,
          disabled: disabled,
          onActivate: () => unawaited(_hideCurrent(choice)),
        ),
      ],
    );
  }

  Widget _mainPill({
    required NgFocusKey focusKey,
    required Key widgetKey,
    required String label,
    required String icon,
    required DiscoveryChoice choice,
    required int totalPicks,
    required bool disabled,
    required VoidCallback onActivate,
  }) => NgFocusableBuilder(
    focusKey: focusKey,
    onKey: (key) => _handleMainRowKey(focusKey, key, choice, totalPicks, onActivate),
    builder: (_, focused) => NgPillView(
      key: widgetKey,
      label: label,
      icon: icon,
      overArt: true,
      underlay: ngDetailUnderlay,
      state: _partState(focused, disabled: disabled),
    ),
  );

  Widget _subPillsRow({required int savedCount, required bool hasDeck}) {
    final savedLabel = savedCount > 0
        ? '${t.ng.findNextSaved}${NgCaptions.separator}${formatCount(savedCount)}'
        : t.ng.findNextSaved;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _smallPill(
          focusKey: NgFindNextKeys.saved,
          widgetKey: const ValueKey('ng-find-next-saved'),
          label: savedLabel,
          icon: 'heart',
          hasDeck: hasDeck,
          onActivate: () => unawaited(_openSavedScreen()),
        ),
        const SizedBox(width: ngPillGap),
        _smallPill(
          focusKey: NgFindNextKeys.history,
          widgetKey: const ValueKey('ng-find-next-history'),
          label: t.fileSources.history,
          icon: 'clock',
          hasDeck: hasDeck,
          onActivate: () => unawaited(_openHistoryScreen()),
        ),
        const SizedBox(width: ngPillGap),
        _smallPill(
          focusKey: NgFindNextKeys.tune,
          widgetKey: const ValueKey('ng-find-next-tune'),
          label: t.ng.findNextTune,
          icon: 'filter',
          hasDeck: hasDeck,
          chosen: _hasFiltersState,
          onActivate: () => unawaited(_openTuneScreen()),
        ),
      ],
    );
  }

  Widget _smallPill({
    required NgFocusKey focusKey,
    required Key widgetKey,
    required String label,
    required String icon,
    required bool hasDeck,
    required VoidCallback onActivate,
    bool chosen = false,
  }) => NgFocusableBuilder(
    focusKey: focusKey,
    onKey: (key) => _handleSubPillKey(focusKey, key, hasDeck: hasDeck, onActivate: onActivate),
    builder: (_, focused) => NgPillView(
      key: widgetKey,
      label: label,
      icon: icon,
      small: true,
      overArt: true,
      underlay: ngDetailUnderlay,
      state: _partState(focused, chosen: chosen),
    ),
  );

  Widget _emptyStateBlock() {
    final noMatches = _noMatchesState;
    final allSeen = _allSeenState;
    final hasFilters = _hasFiltersState;
    final title = noMatches
        ? t.discover.findNext.noMatches
        : allSeen
        ? t.discover.findNext.allDone
        : t.discover.findNext.noPicks;
    final body = noMatches
        ? t.discover.findNext.noMatchesHint
        : allSeen
        ? t.discover.findNext.allDoneHint
        : t.discover.findNext.noPicksHint;
    final actionLabel = noMatches && hasFilters ? t.ng.clear : t.discover.findNext.refresh;
    return NgStateBlock(
      icon: noMatches ? 'filter' : 'compass',
      kind: NgStateKind.empty,
      title: title,
      body: body,
      actions: [
        NgFocusableBuilder(
          focusKey: NgFindNextKeys.emptyAction,
          onKey: _handleEmptyActionKey,
          builder: (_, focused) => NgPillView(
            key: const ValueKey('ng-find-next-empty-action'),
            label: actionLabel,
            state: _partState(focused),
          ),
        ),
      ],
    );
  }

  NgPartState _partState(bool focused, {bool chosen = false, bool disabled = false}) =>
      NgPartState(focused: focused, chosen: chosen, disabled: disabled);

  Widget _titleArt(BuildContext context, NgTokens tokens, DiscoveryChoice choice) {
    final titleStyle = NgKit.text(46, 48, tokens.textPrimary, weight: FontWeight.w700).copyWith(
      letterSpacing: -0.46,
      shadows: [Shadow(color: tokens.focus.liftColor, blurRadius: 10, offset: const Offset(0, 2))],
    );
    final title = Text(
      ngTitleLines(isolateDisplayText(choice.title), titleStyle, NgMovieLayout.titleWidth),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: titleStyle,
    );
    final logo = choice.mediaItem?.clearLogoPath;
    if (logo == null || logo.isEmpty) return title;
    final provider = ngArtProvider(
      context,
      path: logo,
      serverId: choice.mediaItem?.serverId ?? choice.serverId,
      width: NgMovieLayout.logoBox.width,
      height: NgMovieLayout.logoBox.height,
      type: ImageType.logo,
    );
    if (provider == null) return title;
    return ConstrainedBox(
      constraints: BoxConstraints.loose(NgMovieLayout.logoBox),
      child: NgLogoGlow(
        provider: provider,
        builder: (_) => Image(
          image: provider,
          fit: BoxFit.contain,
          alignment: Alignment.bottomLeft,
          errorBuilder: (_, _, _) => title,
        ),
      ),
    );
  }

  MediaItem _backdropItem(DiscoveryChoice choice) {
    if (choice.mediaItem case final item?) return item;
    return MediaItem(
      id: choice.mediaId ?? choice.id,
      backend: MediaBackend.plex,
      kind: choice.mediaKind ?? MediaKind.movie,
      title: choice.title,
      summary: choice.summary,
      year: choice.year,
      artPath: choice.artworkPath,
      thumbPath: choice.artworkPath,
      durationMs: choice.durationMs,
      serverId: choice.serverId,
    );
  }

  List<String> _facts(BuildContext context, DiscoveryChoice choice) {
    final item = choice.mediaItem;
    final duration = ngDuration(choice.durationMs ?? item?.durationMs);
    if (item != null) {
      final pct = ngAudiencePercent(item);
      final genre = (item.genres ?? const <String>[]).firstOrNull;
      return [
        if (item.year != null) '${item.year}',
        if ((item.contentRating ?? '').isNotEmpty) item.contentRating!,
        if (duration.isNotEmpty) duration,
        ?genre,
        if (pct != null) t.ng.s3c.detail.audience(pct: pct),
      ];
    }
    final genre = choice.catalogItem?.genres?.firstOrNull ?? choice.sourceEntry?.genres.firstOrNull;
    final list = [
      if (choice.year != null) '${choice.year}',
      if (duration.isNotEmpty) duration,
      if (genre != null && genre.isNotEmpty) genre,
      if (choice.offlineReady) t.fileSources.offline,
    ];
    if (list.isEmpty && choice.subtitle.isNotEmpty) {
      return [choice.subtitle];
    }
    return list;
  }

  List<Widget> _metaTags(DiscoveryChoice choice) {
    final item = choice.mediaItem;
    final version = item?.mediaVersions?.firstOrNull;
    if (item == null || version == null) return const [];
    final format = NgCopyFormat.of(version, libraryTitle: item.libraryTitle);
    final res = format.resolution == null ? null : ngResolutionWord(format.resolution!);
    final range = ngRangeWord(format, version);
    return [if (res != null) NgTag(res), if (range != null && range != 'SDR') NgTag(range)];
  }

  String _openSubtitle(BuildContext context, DiscoveryChoice choice) {
    final serverName = widget.delegate?.serverNameFor(context, choice) ?? choice.mediaItem?.serverName;
    final item = choice.mediaItem;
    final version = item?.mediaVersions?.firstOrNull;
    final format = version == null ? null : NgCopyFormat.of(version, libraryTitle: item?.libraryTitle);
    final resolution = format?.resolution == null ? null : ngResolutionWord(format!.resolution!);
    final parts = <String>[
      if (serverName != null && serverName.isNotEmpty) t.ng.findNextOnServer(server: serverName),
      ?resolution,
    ];
    if (parts.isNotEmpty) return parts.join(NgCaptions.separator);
    if (choice.offlineReady) return t.fileSources.offline;
    if (choice.subtitle.isNotEmpty) return choice.subtitle;
    return choice.mediaKind?.label ?? t.discover.findNext.title;
  }
}
