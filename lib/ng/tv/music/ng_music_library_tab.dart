import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../widgets/media_context_menu.dart';
import '../../core/music/ng_music_library.dart';
import '../../core/music/ng_music_model.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_rows.dart';
import '../kit/ng_states.dart';
import '../detail/ng_more_panel.dart';
import '../theme/ng_tokens.dart';
import '../widgets/ng_surfaces.dart';
import 'ng_music_parts.dart';

/// What a library tab may do besides OK: Keith's item menu (Hold OK) and a stand-in cover for tests.
abstract class NgMusicLibraryActions {
  const NgMusicLibraryActions();

  Widget decorate(BuildContext context, NgLibraryEntry entry, Widget child) => child;

  void showMenu(BuildContext focusContext) {}

  Widget? artworkFor(NgMusicCard card) => null;
}

class AppNgMusicLibraryActions extends NgMusicLibraryActions {
  const AppNgMusicLibraryActions();

  @override
  Widget decorate(BuildContext context, NgLibraryEntry entry, Widget child) {
    final item = entry.menuItem;
    if (item == null) return child;
    return MediaContextMenu(
      item: item,
      presenter: (context, _, choices) => showNgMorePanel(
        context,
        title: entry.card.title,
        info: NgMoreInfo(subtitle: entry.card.subtitle ?? ''),
        choices: choices,
      ),
      child: child,
    );
  }

  @override
  void showMenu(BuildContext focusContext) =>
      focusContext.findAncestorStateOfType<MediaContextMenuState>()?.showContextMenu(focusContext);
}

/// The Albums, Artists, Playlists and Songs tabs of the Music home: a grid of covers (songs: a list), pages loaded as
/// the D-pad goes down, an A-Z pick and, when there are several music libraries, a switch. OK opens an album,
/// artist or playlist, or plays the song; Hold OK is Keith's item menu.
class NgMusicLibraryTab extends StatefulWidget {
  const NgMusicLibraryTab({
    super.key,
    required this.source,
    required this.actions,
    required this.onOpenLibrary,
    this.right = 48,
  });

  final NgMusicLibrarySource source;
  final NgMusicLibraryActions actions;

  /// Keith's whole library screen (when there is no music library to draw).
  final VoidCallback onOpenLibrary;
  final double right;

  @override
  State<NgMusicLibraryTab> createState() => _NgMusicLibraryTabState();
}

class _NgMusicLibraryTabState extends State<NgMusicLibraryTab> {
  static const double _rowGap = NgMusicLayout.captionHeight + 10;
  static const double _minCard = 118;

  /// The cover size of the grid, set from the width so the columns fill it (N4); at least [_minCard].
  double _card = NgMusicLayout.card;

  double get _rowPitch => _card + _rowGap;
  static const double _songHeight = 44;

  final Map<int, FocusNode> _nodes = {};
  final ScrollController _scroll = ScrollController();
  final FocusNode _letterNode = FocusNode(debugLabel: 'music-letter');
  final FocusNode _libraryNode = FocusNode(debugLabel: 'music-library-switch');

  NgMusicLibrarySource get _source => widget.source;

  @override
  void initState() {
    super.initState();
    _source.addListener(_changed);
  }

  @override
  void dispose() {
    _source.removeListener(_changed);
    for (final n in _nodes.values) {
      n.dispose();
    }
    _letterNode.dispose();
    _libraryNode.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  FocusNode _node(int index) => _nodes.putIfAbsent(index, () => FocusNode(debugLabel: 'music-lib-$index'));

  Future<void> _pickLetter() async {
    final m = t.ng.b11.music;
    final letters = ['#', for (var c = 0x41; c <= 0x5A; c++) String.fromCharCode(c)];
    final pick = await showNgChoiceDialog<String>(
      context,
      title: m.jumpTo,
      current: _source.letter ?? '*',
      options: [('*', m.allLetters), for (final l in letters) (l, l)],
    );
    if (!mounted || pick == null) return;
    await _source.setLetter(pick == '*' ? null : pick);
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (mounted) _letterNode.requestFocus();
  }

  Future<void> _pickLibrary() async {
    final pick = await showNgChoiceDialog<int>(
      context,
      title: t.ng.b11.music.libraryPick,
      current: _source.libraryIndex,
      options: [for (final (i, n) in _source.libraryNames.indexed) (i, n)],
    );
    if (!mounted || pick == null) return;
    await _source.selectLibrary(pick);
    if (mounted) _libraryNode.requestFocus();
  }

  void _reveal(BuildContext cardContext) {
    Scrollable.ensureVisible(
      cardContext,
      alignment: .35,
      duration: NgKit.debugFreezeMotion ? Duration.zero : const Duration(milliseconds: 160),
      curve: NgKit.ease,
    );
  }

  Widget _cell(BuildContext context, int index, {bool autofocus = false}) {
    final size = _card;
    final entry = _source.entryAt(index);
    if (entry == null) {
      return SizedBox(
        width: size,
        height: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: NgTokens.of(context).placeholder,
            borderRadius: BorderRadius.circular(NgMusicLayout.radius),
          ),
        ),
      );
    }
    final card = entry.card;
    return widget.actions.decorate(
      context,
      entry,
      Builder(
        builder: (cardContext) => NgMusicCardView(
          card: card,
          focusNode: _node(index),
          size: size,
          autofocus: autofocus,
          artwork: widget.actions.artworkFor(card),
          onPressed: () => unawaited(card.onOpen?.call(cardContext) ?? Future<void>.value()),
          onMenu: entry.menuItem == null ? null : () => widget.actions.showMenu(cardContext),
          onFocused: () => _reveal(cardContext),
        ),
      ),
    );
  }

  Widget _grid(double width) {
    // Columns of at least [_minCard] wide, then the covers grow to fill the width (8 columns on the 1200 canvas).
    const gap = NgMusicLayout.cardGap;
    final usable = width - 8;
    final columns = ((usable + gap) / (_minCard + gap)).floor().clamp(1, 20);
    _card = ((usable - gap * (columns - 1)) / columns).clamp(_minCard, 148);
    final rows = (_source.count / columns).ceil();
    return ListView.builder(
      controller: _scroll,
      clipBehavior: Clip.hardEdge,
      // ignore: deprecated_member_use
      cacheExtent: _rowPitch * 2,
      itemExtent: _rowPitch,
      itemCount: rows,
      padding: const EdgeInsets.only(left: 8, top: 6, bottom: 60),
      itemBuilder: (context, row) => NgDimRow(
        key: ValueKey('music-lib-row-$row'),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var c = 0; c < columns; c++)
              if (row * columns + c < _source.count) ...[
                if (c > 0) const SizedBox(width: NgMusicLayout.cardGap),
                _cell(context, row * columns + c, autofocus: row == 0 && c == 0),
              ],
          ],
        ),
      ),
    );
  }

  Widget _songs() {
    return ListView.builder(
      controller: _scroll,
      clipBehavior: Clip.hardEdge,
      // ignore: deprecated_member_use
      cacheExtent: _songHeight * 12,
      itemExtent: _songHeight + 4,
      itemCount: _source.count,
      padding: const EdgeInsets.only(top: 6, bottom: 60),
      itemBuilder: (context, index) {
        final entry = _source.entryAt(index);
        if (entry == null) return const SizedBox.shrink();
        final card = entry.card;
        return widget.actions.decorate(
          context,
          entry,
          Builder(
            builder: (rowContext) => Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: NgRow(
                label: card.title,
                caption: card.subtitle,
                height: _songHeight,
                focusNode: _node(index),
                autofocus: index == 0,
                icon: 'music',
                onPressed: () => unawaited(card.onOpen?.call(rowContext) ?? Future<void>.value()),
                onMenu: () => widget.actions.showMenu(rowContext),
                onFocusChange: (focused) {
                  if (focused) _reveal(rowContext);
                },
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final m = t.ng.b11.music;
    final s = _source;
    Widget body;
    if (!s.hasLibrary && !s.loading) {
      body = Padding(
        padding: const EdgeInsets.only(top: 36),
        child: NgStateBlock(
          icon: 'music',
          title: m.libraryTitle,
          body: m.libraryBody,
          actions: [NgPill(label: m.openLibrary, autofocus: true, onPressed: widget.onOpenLibrary)],
        ),
      );
    } else if (s.failed) {
      body = Padding(
        padding: const EdgeInsets.only(top: 36),
        child: NgStateBlock(
          icon: 'alert',
          kind: NgStateKind.error,
          title: m.failed,
          actions: [NgPill(label: t.common.retry, autofocus: true, onPressed: () => unawaited(s.reload()))],
        ),
      );
    } else if (s.loading && s.count == 0) {
      body = Padding(
        padding: const EdgeInsets.only(top: 36),
        child: NgStateBlock(icon: 'music', title: m.loading),
      );
    } else if (s.count == 0) {
      body = Padding(
        padding: const EdgeInsets.only(top: 36),
        child: NgStateBlock(icon: 'music', title: m.libraryEmpty),
      );
    } else {
      body = LayoutBuilder(
        builder: (context, c) => s.view == NgLibraryView.songs
            ? _songs()
            : Transform.translate(
                // The grid is padded 8 so the focus ring of the first column is not clipped; shift it back.
                offset: const Offset(-8, 0),
                child: OverflowBox(
                  alignment: Alignment.topLeft,
                  minWidth: c.maxWidth + 8,
                  maxWidth: c.maxWidth + 8,
                  child: _grid(c.maxWidth - widget.right),
                ),
              ),
      );
    }
    final showLetter = s.hasLibrary && s.view != NgLibraryView.playlists;
    final showSwitch = s.libraryNames.length > 1;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (showLetter || showSwitch)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 2),
            child: Wrap(
              spacing: 8,
              children: [
                if (showLetter)
                  NgPill(
                    label: s.letter == null ? m.jumpTo : '${m.jumpTo}: ${s.letter}',
                    icon: 'list',
                    focusNode: _letterNode,
                    onPressed: () => unawaited(_pickLetter()),
                  ),
                if (showSwitch)
                  NgPill(
                    label: s.libraryNames[s.libraryIndex.clamp(0, s.libraryNames.length - 1)],
                    focusNode: _libraryNode,
                    onPressed: () => unawaited(_pickLibrary()),
                  ),
              ],
            ),
          ),
        Expanded(child: body),
      ],
    );
  }
}
