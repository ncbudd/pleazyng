import 'package:flutter/material.dart';

import '../../../navigation/main_screen_scope.dart';
import '../../../utils/desktop_window_padding.dart';
import '../focus/ng_back_ladder.dart';
import '../focus/ng_focus_scope.dart';
import '../theme/ng_tokens.dart';
import 'ng_menu_panel.dart';
import 'ng_rail.dart';
import 'ng_rail_entries.dart';

/// The behaviour of the TV shell without its data: the rail at rest and open, the content area that Keith's
/// screens and the new Home are hosted in, the profile panel, and the Back ladder (TV-SPEC 3, 14, 18).
///
/// Focus: the rail and the content sit in separate focus scopes, so the content keeps its focused card while
/// the rail is open and Right (or choosing the current page) puts focus straight back on it. Hosted screens
/// reach the rail the way they reach MainScreen's sidebar, through [MainScreenFocusScope.focusSidebar].
///
/// Back, in order (TV-SPEC 18): close the profile panel; close the rail (focus back on the content); let the
/// hosted page fold its own detail; from another page's content, go Home; from Home's content,
/// [onBackAtHome] (press Back twice to exit). The rail never asks to exit.
class NgShellFrame extends StatefulWidget {
  const NgShellFrame({
    super.key,
    required this.entries,
    required this.currentEntryId,
    required this.homeEntryId,
    required this.content,
    required this.onChoose,
    required this.onGoHome,
    required this.onBackAtHome,
    required this.onContentNeedsFocus,
    this.profileMenu,
    this.profileLeading,
    this.onRailOpenChanged,
    this.onBeforeBack,
    this.selectLibrary,
    this.openSettings,
    this.overlay,
  });

  final List<NgRailEntry> entries;
  final String? currentEntryId;

  /// The rail entry of the home page; null when there is no home page (offline).
  final String? homeEntryId;

  /// The page area (an IndexedStack of the pages).
  final Widget content;

  /// Runs a rail entry (select the page, push a screen, reconnect). The frame then closes the rail as fits.
  final ValueChanged<NgRailEntry> onChoose;

  /// Back from the rail on another page: show the home page.
  final VoidCallback onGoHome;

  /// Back on the home page with the rail open: arm or confirm exit.
  final VoidCallback onBackAtHome;

  /// Focus the current page's first item (a page that has no remembered focus).
  final VoidCallback onContentNeedsFocus;

  /// The profile menu's rows, built when the panel opens.
  final List<NgMenuItem> Function()? profileMenu;
  final Widget? profileLeading;
  final ValueChanged<bool>? onRailOpenChanged;

  /// Consulted before the ladder (a fold detail page closing); returns whether it handled Back.
  final bool Function()? onBeforeBack;
  final void Function(String libraryGlobalKey)? selectLibrary;
  final VoidCallback? openSettings;

  /// Painted above everything (the hidden server activity anchor).
  final Widget? overlay;

  @override
  State<NgShellFrame> createState() => NgShellFrameState();
}

class NgShellFrameState extends State<NgShellFrame> {
  final FocusScopeNode _railScope = FocusScopeNode(debugLabel: 'NG rail');
  final FocusScopeNode _contentScope = FocusScopeNode(debugLabel: 'NG content');
  final FocusScopeNode _panelScope = FocusScopeNode(debugLabel: 'NG panel');
  late final NgBackLadder _ladder = NgBackLadder(onExit: _exitBack, onExitArmed: _exitBack);
  final List<VoidCallback> _removeSteps = [];
  bool _railOpen = false;
  bool _railHadFocus = false;
  List<NgMenuItem>? _panelItems;

  bool get isRailOpen => _railOpen;
  bool get isPanelOpen => _panelItems != null;
  FocusScopeNode get contentScope => _contentScope;
  NgBackLadder get ladder => _ladder;

  @override
  void initState() {
    super.initState();
    _railScope.addListener(_onRailFocus);
    // Within a rung the most recently added active step wins: the panel (added after the rail) closes first.
    _removeSteps
      ..add(
        _ladder.add(
          NgBackStep(rung: NgBackRung.closeOverlay, isActive: () => _railOpen, run: closeRail, debugLabel: 'rail'),
        ),
      )
      ..add(
        _ladder.add(
          NgBackStep(rung: NgBackRung.closeOverlay, isActive: () => isPanelOpen, run: closePanel, debugLabel: 'panel'),
        ),
      )
      ..add(
        _ladder.add(
          NgBackStep(
            rung: NgBackRung.popRoute,
            isActive: () => widget.onBeforeBack?.call() ?? false,
            run: () {},
            debugLabel: 'fold detail',
          ),
        ),
      )
      ..add(
        _ladder.add(
          NgBackStep(
            rung: NgBackRung.goHome,
            isActive: () => !_railOpen && widget.homeEntryId != null && widget.currentEntryId != widget.homeEntryId,
            run: _goHome,
            debugLabel: 'home',
          ),
        ),
      );
  }

  @override
  void dispose() {
    for (final remove in _removeSteps) {
      remove();
    }
    _railScope.removeListener(_onRailFocus);
    _railScope.dispose();
    _contentScope.dispose();
    _panelScope.dispose();
    super.dispose();
  }

  /// Back from outside the key path (system back reaching the route).
  void handleBack() => _ladder.handleBack();

  void _exitBack() => widget.onBackAtHome();

  void _onRailFocus() {
    if (_railScope.hasFocus) {
      _railHadFocus = true;
      return;
    }
    // Something moved focus out of the open rail (a tap, a page claiming focus): close it to match.
    if (_railOpen && _railHadFocus && !_panelScope.hasFocus && !isPanelOpen) _setRailOpen(false);
  }

  void _setRailOpen(bool open) {
    if (_railOpen == open) return;
    setState(() {
      _railOpen = open;
      if (!open) _railHadFocus = false;
    });
    widget.onRailOpenChanged?.call(open);
  }

  /// Opens the rail with focus on the current page's entry.
  void openRail() {
    _setRailOpen(true);
    final target = widget.currentEntryId ?? _firstFocusableId();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_railOpen) return;
      final controller = NgFocusScope.maybeOf(context);
      if (target == null || controller == null || !controller.focus(NgRailKeys.entry(target))) {
        _railScope.requestFocus();
      }
    });
  }

  String? _firstFocusableId() {
    for (final entry in widget.entries) {
      if (entry.focusable) return entry.id;
    }
    return null;
  }

  /// Closes the rail. With [restore] the page's focused item takes focus back; otherwise the page focuses
  /// its first item ([NgShellFrame.onContentNeedsFocus]).
  void closeRail({bool restore = true}) {
    _setRailOpen(false);
    if (restore) _contentScope.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _railOpen) return;
      if (restore && _contentScope.hasFocus && _contentScope.focusedChild != null) return;
      widget.onContentNeedsFocus();
    });
  }

  /// Back from another page's content: Home, with its first Keep watching card focused.
  void _goHome() {
    widget.onGoHome();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _railOpen) return;
      widget.onContentNeedsFocus();
    });
  }

  void _choose(NgRailEntry entry) {
    switch (entry.action) {
      case NgRailAction.serverHeader:
        return;
      case NgRailAction.profile:
        _openPanel();
        return;
      case NgRailAction.reconnect:
      case NgRailAction.hiddenLibraries:
        widget.onChoose(entry);
        return;
      case NgRailAction.tab:
      case NgRailAction.library:
        final same = entry.id == widget.currentEntryId && entry.id != widget.homeEntryId;
        widget.onChoose(entry);
        closeRail(restore: same);
        return;
      case NgRailAction.music:
      case NgRailAction.findNext:
      case NgRailAction.nowPlaying:
        closeRail();
        widget.onChoose(entry);
        return;
    }
  }

  void _openPanel() {
    final build = widget.profileMenu;
    if (build == null) return;
    setState(() => _panelItems = build());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _panelItems == null) return;
      NgFocusScope.maybeOf(context)?.focusRegion(NgMenuPanelKeys.region);
    });
  }

  /// Closes the profile panel, back to the profile entry.
  void closePanel() {
    if (_panelItems == null) return;
    setState(() => _panelItems = null);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_railOpen) NgFocusScope.maybeOf(context)?.focus(NgRailKeys.entry('profile'));
    });
  }

  void _runPanelItem(NgMenuItem item) {
    setState(() => _panelItems = null);
    closeRail();
    item.onSelect();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final panelItems = _panelItems;
    return NgBackLadderScope(
      ladder: _ladder,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final viewport = constraints.maxWidth;
          final contentLeft = tokens.railRestWidth;
          return MainScreenFocusScope(
            focusSidebar: openRail,
            sideNavigationWidth: contentLeft,
            reservedSideNavigationWidth: contentLeft,
            foregroundLeft: contentLeft,
            foregroundWidth: (viewport - contentLeft).clamp(0.0, double.infinity),
            viewportWidth: viewport,
            selectLibrary: widget.selectLibrary,
            openSettings: widget.openSettings,
            child: SideNavigationScope(
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  Positioned.fill(child: ColoredBox(color: tokens.base)),
                  Positioned(
                    top: 0,
                    bottom: 0,
                    left: contentLeft,
                    right: 0,
                    child: FocusScope(node: _contentScope, child: widget.content),
                  ),
                  // The open rail dims the page a little; purely visual.
                  Positioned.fill(
                    child: IgnorePointer(
                      child: AnimatedOpacity(
                        opacity: _railOpen ? 1 : 0,
                        duration: tokens.dim,
                        child: ColoredBox(color: tokens.railDim),
                      ),
                    ),
                  ),
                  Positioned(
                    top: 0,
                    bottom: 0,
                    left: 0,
                    child: FocusScope(
                      node: _railScope,
                      child: NgRail(
                        entries: widget.entries,
                        currentId: widget.currentEntryId,
                        open: _railOpen,
                        onChoose: _choose,
                        onClose: () => closeRail(),
                        profileLeading: widget.profileLeading,
                      ),
                    ),
                  ),
                  if (panelItems != null)
                    Positioned(
                      left: tokens.railOpenWidth + tokens.railSheetInset * 2,
                      bottom: tokens.railSheetInset,
                      child: FocusScope(
                        node: _panelScope,
                        child: NgMenuPanel(
                          items: [
                            for (final item in panelItems)
                              NgMenuItem(
                                id: item.id,
                                label: item.label,
                                icon: item.icon,
                                leading: item.leading,
                                trailing: item.trailing,
                                onSelect: () => _runPanelItem(item),
                              ),
                          ],
                          onClose: closePanel,
                        ),
                      ),
                    ),
                  ?widget.overlay,
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
