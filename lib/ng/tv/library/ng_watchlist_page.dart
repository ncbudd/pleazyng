import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../navigation/main_screen_scope.dart';
import '../../../navigation/tv_screen_hooks.dart';
import '../debug/ng_legacy_detector.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart' show NgKeepVisible;
import '../kit/ng_states.dart';
import '../theme/ng_tokens.dart';
import 'ng_sources_page.dart';

/// The Watchlist page: the choices (which list, which kind, which order, search) over a grid of posters. OK opens
/// a title; hold OK to take it off its list. A poster is one stop for the remote: nothing on it is focused apart.
Widget? ngWatchlistPage(BuildContext context, TvWatchlist page) => _NgWatchlist(page: page);

const Size _poster = Size(124, 186);
const double _gap = 16;

class _NgWatchlist extends StatefulWidget {
  const _NgWatchlist({required this.page});

  final TvWatchlist page;

  @override
  State<_NgWatchlist> createState() => _NgWatchlistState();
}

class _NgWatchlistState extends State<_NgWatchlist> {
  final FocusNode _page = FocusNode(debugLabel: 'watchlist', canRequestFocus: false, skipTraversal: true);

  /// One node per poster and control, by id: the highlight stays on a title when the list around it changes.
  final Map<String, FocusNode> _nodes = {};

  /// The poster or control the remote was on last: where the page picks up when it is chosen again.
  String? _last;

  /// Where focus goes after this frame, when the focused poster left the list.
  String? _pending;

  TvWatchlist get p => widget.page;

  static String _controlId(int i) => '#control:$i';
  static const String _searchId = '#search';
  static const String _emptyId = '#empty';

  FocusNode _node(String id) => _nodes.putIfAbsent(id, () {
    final node = FocusNode(debugLabel: 'watchlist: $id');
    node.addListener(() {
      if (node.hasFocus) _last = id;
    });
    return node;
  });

  @override
  void initState() {
    super.initState();
    p.focusNode.addListener(_landed);
  }

  @override
  void didUpdateWidget(_NgWatchlist old) {
    super.didUpdateWidget(old);
    if (old.page.focusNode != p.focusNode) {
      old.page.focusNode.removeListener(_landed);
      p.focusNode.addListener(_landed);
    }
    // The focused poster can leave the list (removed, filtered out): go to the one that took its place, or to the
    // last one, or to the page's start.
    final before = [for (final card in old.page.cards) card.id];
    final i = before.indexWhere((id) {
      final node = _nodes[id];
      return node != null && node.enclosingScope?.focusedChild == node;
    });
    if (i >= 0 && !p.cards.any((card) => card.id == before[i])) {
      _pending = p.cards.isEmpty ? _startId : p.cards[math.min(i, p.cards.length - 1)].id;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final id = _pending;
        _pending = null;
        if (mounted && id != null) _focus(id);
      });
    }
    // Nodes of posters that left would otherwise pile up while a long list is paged and filtered.
    final live = {for (final card in p.cards) card.id};
    _nodes.removeWhere((id, node) {
      if (id.startsWith('#') || live.contains(id)) return false;
      WidgetsBinding.instance.addPostFrameCallback((_) => node.dispose());
      return true;
    });
    if (_last != null && !_last!.startsWith('#') && !live.contains(_last)) _last = null;
    // The shell can hand over focus before anything here was built to take it: pass it on now.
    if (p.focusNode.hasPrimaryFocus) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _landed();
      });
    }
  }

  /// Where an empty page, or a page whose posters are still loading, takes the remote.
  String get _startId => p.emptyAction != null ? _emptyId : _controlId(0);

  /// The shell hands the page its focus through [TvWatchlist.focusNode]: pass it on to the poster the remote left,
  /// else the first poster, else the page's start.
  void _landed() {
    if (!p.focusNode.hasPrimaryFocus) return;
    final last = _last;
    if (last != null && _focus(last)) return;
    if (p.cards.isNotEmpty && _focus(p.cards.first.id)) return;
    _focus(_startId);
  }

  bool _focus(String id) {
    final node = _nodes[id];
    if (node?.context?.mounted != true) return false;
    node!.requestFocus();
    return true;
  }

  KeyEventResult _onKey(FocusNode _, KeyEvent event) {
    if (event is KeyUpEvent) return KeyEventResult.ignored;
    final key = event.logicalKey;
    final direction = key == LogicalKeyboardKey.arrowLeft
        ? -1
        : key == LogicalKeyboardKey.arrowRight
        ? 1
        : 0;
    if (direction == 0 || !_atRowEnd(direction)) return KeyEventResult.ignored;
    // Left from the first of a row opens the menu, as on every page of the shell. A held Left stops at the edge,
    // and Right from the last of a row stays there instead of jumping to another row.
    if (direction < 0 && event is KeyDownEvent) MainScreenFocusScope.focusSidebarOf(context);
    return KeyEventResult.handled;
  }

  /// Nothing further left (-1) or right (1) in the focused row.
  bool _atRowEnd(int direction) {
    final from = FocusManager.instance.primaryFocus;
    if (from == null) return false;
    final rect = from.rect;
    return !_page.traversalDescendants.any((node) {
      final other = node.rect;
      return node != from &&
          other.top < rect.bottom &&
          other.bottom > rect.top &&
          (other.center.dx - rect.center.dx) * direction > 0;
    });
  }

  @override
  void dispose() {
    p.focusNode.removeListener(_landed);
    _page.dispose();
    for (final node in _nodes.values) {
      node.dispose();
    }
    super.dispose();
  }

  Widget _header(BuildContext context, NgTokens tokens) => NgKeepVisible(
    child: Padding(
      padding: const EdgeInsets.only(top: 24, bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Flexible(
                child: Text(p.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: tokens.pageTitle),
              ),
              if (p.count != null) ...[
                const SizedBox(width: 10),
                Text(p.count!, style: NgKit.text(15, 20, tokens.textSecondary, weight: FontWeight.w600)),
              ],
              if (p.loading) ...[const SizedBox(width: 14), const NgSpinnerMark(size: 16)],
            ],
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              for (final (i, control) in p.controls.indexed)
                NgPill(
                  key: ValueKey('watchlist-control-$i'),
                  label: control.label,
                  icon: control.glyph,
                  small: true,
                  chosen: control.selected,
                  focusNode: _node(_controlId(i)),
                  onPressed: control.onTap,
                ),
              NgPill(
                key: const ValueKey('watchlist-search'),
                label: p.query.isEmpty ? p.searchLabel : '“${p.query}”',
                icon: 'search',
                small: true,
                chosen: p.query.isNotEmpty,
                focusNode: _node(_searchId),
                onPressed: () => unawaited(ngSourcesSearch(context, p.searchLabel, p.query, p.onSearch)),
              ),
              if (p.refresh case final refresh?)
                NgPill(
                  key: const ValueKey('watchlist-refresh'),
                  label: refresh.label,
                  icon: refresh.glyph,
                  small: true,
                  enabled: refresh.enabled,
                  onPressed: refresh.onTap,
                ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _card(TvWatchlistCard card) => NgSourceCard(
    key: ValueKey(card.id),
    focusNode: _node(card.id),
    title: card.title,
    subtitle: card.caption.isEmpty ? null : card.caption,
    cover: card.cover,
    size: _poster,
    onTap: card.onTap,
    onMenu: card.menu.isEmpty
        ? null
        : () => unawaited(ngSourcesMenu(context, card.title, [TvSourcesMenuGroup(items: card.menu)])),
  );

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final left = tokens.contentLeft - tokens.railRestWidth;
    return NgSurface(
      name: 'watchlist',
      child: ColoredBox(
        color: tokens.base,
        child: Focus(
          focusNode: _page,
          onKeyEvent: _onKey,
          child: Stack(
            children: [
              // The shell focuses this; [_landed] sends the remote on to a poster.
              Focus(focusNode: p.focusNode, skipTraversal: true, child: const SizedBox.shrink()),
              CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: EdgeInsets.only(left: left, right: tokens.contentRightInset),
                    sliver: SliverToBoxAdapter(child: _header(context, tokens)),
                  ),
                  if (p.cards.isNotEmpty)
                    SliverPadding(
                      padding: EdgeInsets.only(left: left, right: tokens.contentRightInset, top: 6),
                      sliver: SliverLayoutBuilder(
                        builder: (context, box) {
                          final width = box.crossAxisExtent;
                          final columns = ((width + _gap) / (_poster.width + _gap)).floor().clamp(1, 12);
                          return SliverPadding(
                            // Whole columns at the poster's own width; what is left over stays on the right.
                            padding: EdgeInsets.only(
                              right: math.max(0, width - columns * (_poster.width + _gap) + _gap),
                            ),
                            sliver: SliverGrid.builder(
                              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                crossAxisCount: columns,
                                mainAxisExtent: _poster.height + 66,
                                crossAxisSpacing: _gap,
                                mainAxisSpacing: 10,
                              ),
                              itemCount: p.cards.length,
                              findChildIndexCallback: (key) {
                                final i = p.cards.indexWhere((card) => ValueKey(card.id) == key);
                                return i < 0 ? null : i;
                              },
                              itemBuilder: (context, i) => _card(p.cards[i]),
                            ),
                          );
                        },
                      ),
                    ),
                  if (p.more.isNotEmpty)
                    SliverPadding(
                      padding: EdgeInsets.only(left: left, right: tokens.contentRightInset, top: 12),
                      sliver: SliverToBoxAdapter(
                        child: Wrap(
                          spacing: 10,
                          runSpacing: 8,
                          children: [
                            for (final more in p.more)
                              NgPill(
                                label: more.label,
                                icon: more.glyph,
                                small: true,
                                enabled: more.enabled,
                                onPressed: more.onTap,
                              ),
                          ],
                        ),
                      ),
                    ),
                  if (p.emptyText case final empty?)
                    SliverPadding(
                      padding: EdgeInsets.only(left: left, right: tokens.contentRightInset, top: 34),
                      sliver: SliverToBoxAdapter(
                        child: NgStateBlock(
                          icon: 'inbox',
                          title: empty,
                          actions: [
                            if (p.emptyAction case final action?)
                              NgPill(
                                key: const ValueKey('watchlist-empty-action'),
                                label: action.label,
                                icon: action.glyph,
                                focusNode: _node(_emptyId),
                                onPressed: action.onTap,
                              ),
                          ],
                        ),
                      ),
                    ),
                  const SliverToBoxAdapter(child: SizedBox(height: 48)),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
