import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../core/music/ng_music_model.dart';
import '../debug/ng_legacy_detector.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_states.dart';
import '../onboarding/ng_onb_page.dart';
import '../theme/ng_tokens.dart';
import 'ng_music_parts.dart';

/// What the artist page does besides drawing (the app version uses Keith's playback, pin and discovery code).
abstract class NgArtistActions {
  const NgArtistActions();

  Future<void> play(BuildContext context, MediaItem artist, {bool shuffle = false});

  bool canInstantMix(BuildContext context, MediaItem artist) => false;

  Future<void> instantMix(BuildContext context, MediaItem artist) async {}

  Future<void> discovery(BuildContext context, MediaItem artist) async {}

  bool canPin(BuildContext context, MediaItem artist) => false;

  Future<void> pin(BuildContext context, MediaItem artist) async {}

  Future<void> openAlbum(BuildContext context, MediaItem album);

  void openClassic(BuildContext context, MediaItem artist);

  /// Wraps [child] with the item menu of [item]; [showMenu] then finds it.
  Widget decorate(BuildContext context, MediaItem item, Widget child) => child;

  void showMenu(BuildContext focusContext) {}

  Widget? artworkFor(MediaItem item) => null;
}

/// The NG artist page (`mus-04`): a round portrait, the name and facts, Play, Shuffle, Artist radio and More, the
/// start of the biography, then the discography as rows of album covers. OK on a cover opens the album, Hold OK its menu.
class NgArtistPage extends StatefulWidget {
  const NgArtistPage({super.key, required this.source, required this.actions, this.showClock = true});

  final NgArtistSource source;
  final NgArtistActions actions;
  final bool showClock;

  @override
  State<NgArtistPage> createState() => _NgArtistPageState();
}

class _NgArtistPageState extends State<NgArtistPage> {
  final Map<String, FocusNode> _nodes = {};
  final ScrollController _page = ScrollController();
  final GlobalKey _viewport = GlobalKey();
  final Map<String, GlobalKey> _rowKeys = {};
  final FocusNode _moreNode = FocusNode(debugLabel: 'artist-more');

  NgArtistSource get _source => widget.source;
  NgArtistData get _data => _source.data;

  @override
  void initState() {
    super.initState();
    _source.addListener(_changed);
    unawaited(_source.load());
  }

  @override
  void dispose() {
    _source.removeListener(_changed);
    for (final n in _nodes.values) {
      n.dispose();
    }
    _moreNode.dispose();
    _page.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  FocusNode _nodeFor(String rowId, NgMusicCard card) =>
      _nodes.putIfAbsent('$rowId/${card.key}', () => FocusNode(debugLabel: 'artist-card $rowId/${card.key}'));

  Future<void> _more() async {
    final m = t.ng.b11.music;
    final artist = _data.artist;
    final options = <(String, String)>[
      if (widget.actions.canInstantMix(context, artist)) ('mix', t.music.instantMix),
      ('discovery', t.musicExperience.title),
      if (widget.actions.canPin(context, artist)) ('pin', t.musicTools.pinToHome),
      ('menu', m.moreArtistActions),
      ('classic', m.classicArtist),
    ];
    final pick = await showNgChoiceDialog<String>(context, title: artist.displayTitle, options: options);
    if (!mounted) return;
    switch (pick) {
      case 'mix':
        await widget.actions.instantMix(context, artist);
      case 'discovery':
        await widget.actions.discovery(context, artist);
      case 'pin':
        await widget.actions.pin(context, artist);
      case 'menu':
        widget.actions.showMenu(_moreNode.context ?? context);
      case 'classic':
        widget.actions.openClassic(context, artist);
    }
    if (mounted && pick != 'classic') _moreNode.requestFocus();
  }

  void _revealRow(String rowId) {
    final rowBox = _rowKeys[rowId]?.currentContext?.findRenderObject();
    final viewBox = _viewport.currentContext?.findRenderObject();
    if (!_page.hasClients || rowBox is! RenderBox || viewBox is! RenderBox || !rowBox.attached) return;
    final top = rowBox.localToGlobal(Offset.zero, ancestor: viewBox).dy;
    var target = _page.offset;
    if (top < 0) {
      target += top;
    } else if (top + rowBox.size.height > viewBox.size.height) {
      target += top + rowBox.size.height - viewBox.size.height;
    }
    target = target.clamp(0.0, _page.position.maxScrollExtent);
    if ((target - _page.offset).abs() < .5) return;
    if (NgKit.debugFreezeMotion) {
      _page.jumpTo(target);
    } else {
      unawaited(_page.animateTo(target, duration: const Duration(milliseconds: 240), curve: NgKit.ease));
    }
  }

  late final NgMusicCardActions _cardActions = _AlbumCardActions(this);

  NgMusicRow _row(NgArtistGroup g) => NgMusicRow(
    id: g.id,
    title: g.title,
    cards: [
      for (final a in g.albums)
        NgMusicCard(
          key: a.globalKey,
          title: a.displayTitle,
          subtitle: a.year == null ? null : '${a.year}',
          kind: NgMusicCardKind.album,
          item: a,
          artPath: a.thumbPath,
          serverId: a.serverId,
          onOpen: (context) => widget.actions.openAlbum(context, a),
        ),
    ],
  );

  Widget _discography() {
    final m = t.ng.b11.music;
    final d = _data;
    if (d.failed) {
      return NgStateBlock(
        icon: 'alert',
        kind: NgStateKind.error,
        title: m.artistFailed,
        actions: [NgPill(label: t.common.retry, onPressed: () => unawaited(_source.load()))],
      );
    }
    if (d.loading && d.groups.isEmpty) return NgStateBlock(icon: 'music', title: m.artistLoading);
    if (d.groups.isEmpty) return NgStateBlock(icon: 'music', title: m.artistEmpty);
    return SingleChildScrollView(
      key: _viewport,
      controller: _page,
      clipBehavior: Clip.hardEdge,
      padding: const EdgeInsets.only(top: 4, bottom: 40),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final g in d.groups)
            Padding(
              padding: const EdgeInsets.only(bottom: NgMusicLayout.rowGap),
              child: NgMusicRowView(
                key: _rowKeys.putIfAbsent(g.id, () => GlobalKey()),
                row: _row(g),
                actions: _cardActions,
                nodeFor: (card) => _nodeFor(g.id, card),
                onPressed: (context, card) => unawaited(card.onOpen?.call(context) ?? Future<void>.value()),
                onFocused: () => _revealRow(g.id),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final m = t.ng.b11.music;
    final artist = _data.artist;
    final facts = [
      if (artist.genres != null && artist.genres!.isNotEmpty) artist.genres!.take(3).join(', '),
      if (_data.albumCount > 0) m.albumCount(n: _data.albumCount),
    ].join('  ·  ');
    final bio = artist.summary;
    return NgSurface(
      name: 'music-artist',
      child: Material(
        color: tokens.base,
        child: LayoutBuilder(
          builder: (context, constraints) => FocusTraversalGroup(
            policy: ReadingOrderTraversalPolicy(),
            child: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned.fill(
                  child: NgMusicBackdrop(
                    item: artist,
                    size: constraints.biggest,
                    artwork: widget.actions.artworkFor(artist),
                  ),
                ),
                Positioned(
                  left: 48,
                  top: 40,
                  child: NgMusicCover(
                    path: artist.thumbPath,
                    serverId: artist.serverId,
                    size: 120,
                    round: true,
                    glyph: 'music',
                    artwork: widget.actions.artworkFor(artist),
                  ),
                ),
                Positioned(
                  left: 192,
                  right: tokens.contentRightInset + 120,
                  top: 44,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        artist.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: NgKit.text(30, 36, tokens.textPrimary, weight: FontWeight.w700),
                      ),
                      if (facts.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(facts, style: NgKit.text(13, 18, tokens.textBody, weight: FontWeight.w500)),
                      ],
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          NgPill(
                            label: t.common.play,
                            icon: 'play',
                            autofocus: true,
                            onPressed: () => unawaited(widget.actions.play(context, artist)),
                          ),
                          NgPill(
                            label: t.common.shuffle,
                            icon: 'shuffle',
                            onPressed: () => unawaited(widget.actions.play(context, artist, shuffle: true)),
                          ),
                          if (widget.actions.canInstantMix(context, artist))
                            NgPill(
                              label: m.artistRadio,
                              icon: 'radio',
                              onPressed: () => unawaited(widget.actions.instantMix(context, artist)),
                            ),
                          widget.actions.decorate(
                            context,
                            artist,
                            Builder(
                              builder: (pillContext) => NgPill(
                                label: m.more,
                                focusNode: _moreNode,
                                onPressed: () => unawaited(_more()),
                                onLongPress: () => widget.actions.showMenu(pillContext),
                              ),
                            ),
                          ),
                        ],
                      ),
                      if (bio != null && bio.isNotEmpty) ...[
                        const SizedBox(height: 10),
                        Text(
                          bio,
                          maxLines: 3,
                          overflow: TextOverflow.ellipsis,
                          style: NgKit.text(12, 17, tokens.textSecondary, weight: FontWeight.w500),
                        ),
                      ],
                    ],
                  ),
                ),
                Positioned(left: 48, right: 0, top: 206, bottom: 40, child: _discography()),
                if (widget.showClock) const Positioned(right: 48, top: 27, child: NgClock()),
                Positioned(
                  left: 48,
                  bottom: 14,
                  child: IgnorePointer(child: NgKeyHints([('OK', m.hintOpenAlbum), (m.holdOk, m.hintHold)])),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AlbumCardActions extends NgMusicCardActions {
  const _AlbumCardActions(this.state);

  final _NgArtistPageState state;

  @override
  Widget decorate(BuildContext context, NgMusicCard card, Widget child) =>
      card.item == null ? child : state.widget.actions.decorate(context, card.item!, child);

  @override
  bool hasMenu(NgMusicCard card) => card.item != null;

  @override
  void showMenu(BuildContext focusContext, NgMusicCard card) => state.widget.actions.showMenu(focusContext);

  @override
  Widget? artworkFor(NgMusicCard card) => card.item == null ? null : state.widget.actions.artworkFor(card.item!);
}
