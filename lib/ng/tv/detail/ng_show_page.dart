import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../utils/media_image_helper.dart';
import '../../core/detail/ng_detail_prefs.dart';
import '../../core/detail/ng_detail_controller.dart';
import '../../core/detail/ng_extras.dart';
import '../../core/media/ng_format.dart';
import '../home/ng_captions.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../onboarding/ng_onb_page.dart';
import '../parts/ng_art.dart';
import '../parts/ng_fit_lines.dart';
import '../parts/ng_logo_glow.dart';
import '../theme/ng_tokens.dart';
import 'ng_detail_actions.dart';
import 'ng_detail_backdrop.dart';
import 'ng_detail_parts.dart';
import 'ng_detail_scrim.dart';
import 'ng_more_panel.dart';
import 'ng_movie_page.dart';
import 'ng_season_page.dart';
import 'ng_season_picker.dart';
import 'ng_tracks_line.dart';
import '../widgets/ng_surfaces.dart' show NgFormatTag;

/// Board positions of the show page (S2 show, 960 x 540 dp) from the left and top.
abstract final class NgShowLayout {
  static const double synopsisWidth = 500;
  static const double tileTop = 182;
  static const double tabsLeft = NgMovieLayout.left - 6;
  static const double tabsTop = 232;
  static const double factsTop = 262;
  static const double episodesTop = 272;

  /// The main row's capsules are 64 px (40 dp) at 1920.
  static const double mainRow = NgMovieLayout.mainRow;

  /// The rows under the strip sit 36 px (22 dp) under its text; an episode in focus first makes room for its title
  /// (two lines) and the two-line plot that open under the card.
  static const double belowStrip = 22;
  static const double stripRest = 8 + 33 + 4 + 32;
  static const double stripFocused = stripRest;
  static const double descriptionTop = 458;
  static const double descriptionWidth = 600;

  /// The cast row sits on the bottom edge (its photos end 16 above it); the S2 board's 540 high canvas has no
  /// room for it, the 675 high TV canvas does.
  static const double castFromBottom = 107;
  static const double castTitleFromBottom = 135;
  static const double castMinHeight = 640;

  /// While another row follows the cast row, the cast row could sit this much higher so the next row's title peeks
  /// in at the bottom edge. R4: no half-clipped title; the next row is simply below the edge and the page scrolls to
  /// it, so the description keeps 20+ dp clear of the Cast & crew title.
  static const double nextRowPeek = 0;
}

/// The NG show page (S2 show): the backdrop as on a movie (with the show's lower tone), logo, facts with the best
/// quality tags, a two-line synopsis; one Play tile for the next episode with Trailer, Watchlist and More; season
/// tabs with their episode counts; the season's episodes as 176 x 99 cards (the next one first at the content
/// edge, the one before it peeking at .55); the focused (or next) episode's description under the row.
class NgShowPage extends StatefulWidget {
  const NgShowPage({super.key, required this.controller, required this.actions, this.extras});

  final NgDetailController controller;
  final NgDetailActions actions;

  /// The title's bonus extras (a row under Cast, and See all extras in the More panel), when it has any.
  final NgExtras? extras;

  @override
  State<NgShowPage> createState() => _NgShowPageState();
}

class _NgShowPageState extends State<NgShowPage> {
  final FocusNode _playNode = FocusNode(debugLabel: 'ng-show-play');
  final Map<String, FocusNode> _tabNodes = {};
  final FocusNode _seasonPillNode = FocusNode(debugLabel: 'ng-show-season-pill');
  late final NgDetailScrimController _scrim = NgDetailScrimController(primary: () => _playNode);
  ScrollController? _episodes;
  final ScrollController _castScroll = ScrollController();
  String? _episodesFor;

  /// Cast or Extras holds focus: the page moves up so the Extras row shows above the safe line.
  final Set<String> _lowerRows = {};

  bool get _lowerFocused => _lowerRows.isNotEmpty;

  void _lowerFocus(String row, bool focused) =>
      mounted ? setState(() => focused ? _lowerRows.add(row) : _lowerRows.remove(row)) : null;

  NgDetailController get _c => widget.controller;

  bool get _hasExtras => widget.extras?.previews.isNotEmpty ?? false;

  bool get _hasRelated => _c.related.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _c.addListener(_changed);
    widget.extras?.addListener(_changed);
  }

  @override
  void didUpdateWidget(NgShowPage old) {
    super.didUpdateWidget(old);
    if (old.extras == widget.extras) return;
    old.extras?.removeListener(_changed);
    widget.extras?.addListener(_changed);
  }

  @override
  void dispose() {
    _c.removeListener(_changed);
    widget.extras?.removeListener(_changed);
    _playNode.dispose();
    _seasonPillNode.dispose();
    _scrim.dispose();
    for (final n in _tabNodes.values) {
      n.dispose();
    }
    _episodes?.dispose();
    _castScroll.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  FocusNode _tabNode(String key) => _tabNodes.putIfAbsent(key, () => FocusNode(debugLabel: 'season $key'));

  /// The episode list of the current season scrolls so the next episode (or the first unwatched) is first in view.
  ScrollController _episodeScroll(MediaItem season, List<MediaItem> eps) {
    final key = '${season.globalKey}/${eps.length}';
    if (_episodesFor == key && _episodes != null) return _episodes!;
    _episodes?.dispose();
    _episodesFor = key;
    final start = _startIndex(eps);
    _episodes = ScrollController(initialScrollOffset: start * NgEpisodeCard.pitch);
    return _episodes!;
  }

  int _startIndex(List<MediaItem> eps) {
    final next = _c.nextEpisode;
    var i = next == null ? -1 : eps.indexWhere((e) => e.globalKey == next.globalKey);
    if (i < 0) i = eps.indexWhere((e) => !e.isWatched);
    return math.max(0, i);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final tokens = NgTokens.of(context);
        return widget.actions.decorate(
          context,
          _c.item,
          _scrim.wrap(
            ColoredBox(
              color: tokens.base,
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  Positioned.fill(
                    child: NgDetailBackdrop(item: _c.item, size: size, tone: NgDetailTone.show),
                  ),
                  Positioned.fill(child: NgDetailScrimLayer(controller: _scrim)),
                  AnimatedPositioned(
                    duration: NgKit.debugFreezeMotion ? Duration.zero : const Duration(milliseconds: 260),
                    curve: NgKit.ease,
                    left: 0,
                    top: _lowerFocused ? -_lowerShift(size, tokens) : 0,
                    width: size.width,
                    height: size.height + _lowerShift(size, tokens) + 40,
                    child: Stack(clipBehavior: Clip.none, children: _content(context, size, tokens)),
                  ),
                  NgDetailTopFade(controller: _scrim),
                  const Positioned(right: NgMovieLayout.right, top: 27, child: NgClock()),
                ],
              ),
            ),
          ),
          onPlayTrailer: _c.trailer == null ? null : () => widget.actions.playTrailer(context, _c.trailer!),
          more: _moreInfo(),
          extras: widget.extras,
          streamItem: _c.nextEpisode,
        );
      },
    );
  }

  bool _castShown(Size size) => _c.people.isNotEmpty && size.height >= NgShowLayout.castMinHeight;

  /// Extras and More like this only where the canvas has the room the cast row has (the 675 dp TV canvas).
  bool _extrasShown(Size size) => _hasExtras && size.height >= NgShowLayout.castMinHeight;

  bool _relatedShown(Size size) => _hasRelated && size.height >= NgShowLayout.castMinHeight;

  /// The rows under the episodes run Cast, Extras, More like this; the first present one sits on the bottom edge.
  /// While another row follows the cast row, the cast row is lifted [NgShowLayout.nextRowPeek] so the next title
  /// shows.
  double _castTitleTop(Size size) {
    final season = _c.season;
    final eps = season == null ? null : _c.episodesOf(season);
    if (eps == null || eps.isEmpty) {
      return size.height -
          NgShowLayout.castTitleFromBottom -
          (_extrasShown(size) || _relatedShown(size) ? NgShowLayout.nextRowPeek : 0);
    }
    // Right under the episode strip (36 px), not on the bottom edge: no dead space, and the room for the plot is
    // only made while an episode holds focus.
    return NgShowLayout.episodesTop +
        NgEpisodeCard.size.height +
        (_episodeFocused ? NgShowLayout.stripFocused : NgShowLayout.stripRest) +
        NgShowLayout.belowStrip;
  }

  bool _episodeFocused = false;

  /// The first row after the cast row: 12 under the cast row (the page moves up to show it), or in the cast row's
  /// place when there is no cast.
  double _afterCastTop(Size size) => _castShown(size)
      // The next row stays below the bottom edge at rest (R4: no half-clipped title), whatever the cast row's place.
      ? math.max(_castTitleTop(size), size.height - NgShowLayout.castTitleFromBottom) +
            (NgShowLayout.castTitleFromBottom - NgShowLayout.castFromBottom) +
            NgPersonTile.photo +
            5 +
            30 +
            8 +
            12
      : size.height - NgShowLayout.castTitleFromBottom;

  double _extrasTitleTop(Size size) => _afterCastTop(size);

  double _relatedTitleTop(Size size, NgTokens tokens) =>
      _extrasShown(size) ? _extrasTitleTop(size) + 22 + NgEpisodeCard.size.height + 54 + 12 : _afterCastTop(size);

  /// How far the page moves up while a row under the episodes has focus: enough for the last row to show above
  /// the safe line.
  double _lowerShift(Size size, NgTokens tokens) {
    final double bottom;
    if (_relatedShown(size)) {
      bottom = _relatedTitleTop(size, tokens) + 30 + tokens.posterSize.height + 46 + 8;
    } else if (_extrasShown(size)) {
      bottom = _extrasTitleTop(size) + 22 + NgEpisodeCard.size.height + 40;
    } else {
      return 0;
    }
    return math.max(0, bottom - (size.height - 27));
  }

  List<Widget> _content(BuildContext context, Size size, NgTokens tokens) {
    final item = _c.item;
    final season = _c.season;
    final eps = season == null ? null : _c.episodesOf(season);
    return [
      Positioned(
        key: const ValueKey('title'),
        left: NgMovieLayout.left,
        top: 0,
        height: NgMovieLayout.logoBottom,
        width: math.min(NgMovieLayout.titleWidth, size.width - 2 * NgMovieLayout.left),
        child: Align(alignment: Alignment.bottomLeft, child: _titleArt(context, tokens)),
      ),
      Positioned(
        key: const ValueKey('meta'),
        left: NgMovieLayout.left,
        top: NgMovieLayout.metaTop,
        right: NgMovieLayout.right,
        child: Align(
          alignment: Alignment.centerLeft,
          child: NgFactsLine(
            _facts(),
            badges: {if ((item.contentRating ?? '').isNotEmpty) _yearRange(item) != null ? 1 : 0},
            trailing: [for (final b in _badges(eps)) NgFormatTag(label: b, accent: b == '4K')],
          ),
        ),
      ),
      if ((item.summary ?? '').isNotEmpty)
        Positioned(
          key: const ValueKey('synopsis'),
          left: NgMovieLayout.left,
          top: NgMovieLayout.synopsisTop,
          width: NgShowLayout.synopsisWidth,
          child: NgFitLines(item.summary!, maxLines: 2, style: NgKit.text(12.5, 18, tokens.textBody)),
        ),
      Positioned(
        key: const ValueKey('actions'),
        left: NgMovieLayout.controlLeft,
        top: NgShowLayout.tileTop,
        // Down from any action lands on the chosen season's tab (or the season pill), not on whichever tab happens
        // to lie under the action: a tab in focus becomes the chosen season.
        child: _scrim.markAction(
          'actions',
          Focus(
            skipTraversal: true,
            canRequestFocus: false,
            onKeyEvent: (node, event) {
              if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.arrowDown) {
                return KeyEventResult.ignored;
              }
              final season = _c.season;
              if (season == null || _c.seasons.isEmpty) return KeyEventResult.ignored;
              final target = NgSeasonSwitcher.picker(_c.seasons) ? _seasonPillNode : _tabNodes[season.globalKey];
              if (target == null || !target.canRequestFocus) return KeyEventResult.ignored;
              target.requestFocus();
              return KeyEventResult.handled;
            },
            child: _actions(context),
          ),
        ),
      ),
      if (_c.seasons.isNotEmpty && !NgSeasonSwitcher.picker(_c.seasons))
        Positioned(
          key: const ValueKey('tabs-line'),
          left: NgMovieLayout.left,
          right: NgMovieLayout.right,
          top: NgShowLayout.tabsTop + 31,
          height: 1,
          child: const ColoredBox(color: Color(0x14FFFFFF)),
        ),
      if (_c.seasons.isNotEmpty)
        Positioned(
          key: const ValueKey('tabs'),
          left: NgShowLayout.tabsLeft,
          top: NgShowLayout.tabsTop,
          right: 300,
          child: _scrim.markAction(
            'tabs',
            _tabs(tokens, season == null || eps == null || eps.isEmpty ? null : _seasonFacts(eps)),
          ),
        ),
      if (season != null && eps != null && eps.isNotEmpty) ...[
        Positioned(
          key: const ValueKey('episodes'),
          left: 0,
          top: NgShowLayout.episodesTop - 12,
          width: size.width,
          height: NgEpisodeCard.size.height + 54 + 24,
          child: _scrim.markAction('episodes', _episodeRow(context, season, eps, size)),
        ),
      ],
      if (_castShown(size)) ...[
        AnimatedPositioned(
          duration: NgKit.debugFreezeMotion ? Duration.zero : const Duration(milliseconds: 260),
          curve: NgKit.ease,
          key: const ValueKey('cast-title'),
          left: NgMovieLayout.left,
          top: _castTitleTop(size),
          child: NgRowTitle(t.ng.s3c.detail.cast),
        ),
        AnimatedPositioned(
          duration: NgKit.debugFreezeMotion ? Duration.zero : const Duration(milliseconds: 260),
          curve: NgKit.ease,
          key: const ValueKey('cast'),
          left: 0,
          top: _castTitleTop(size) + (NgShowLayout.castTitleFromBottom - NgShowLayout.castFromBottom),
          width: size.width,
          height: NgPersonTile.photo + 5 + 30 + 8,
          child: Focus(
            skipTraversal: true,
            canRequestFocus: false,
            onFocusChange: (f) => _lowerFocus('cast', f),
            child: NgCastRow(
              people: _c.people,
              serverId: _c.item.serverId,
              controller: _castScroll,
              canvasWidth: size.width,
              onOpen: (p) => widget.actions.openPerson(context, _c.item, p),
            ),
          ),
        ),
      ],
      if (_extrasShown(size)) ...[
        AnimatedPositioned(
          duration: NgKit.debugFreezeMotion ? Duration.zero : const Duration(milliseconds: 260),
          curve: NgKit.ease,
          key: const ValueKey('extras-title'),
          left: NgMovieLayout.left,
          top: _extrasTitleTop(size),
          child: NgRowTitle(t.bonusExtras.title),
        ),
        AnimatedPositioned(
          duration: NgKit.debugFreezeMotion ? Duration.zero : const Duration(milliseconds: 260),
          curve: NgKit.ease,
          key: const ValueKey('extras'),
          left: 0,
          top: _extrasTitleTop(size) + 22 - 12,
          width: size.width,
          height: NgEpisodeCard.size.height + 60,
          child: Focus(
            skipTraversal: true,
            canRequestFocus: false,
            onFocusChange: (f) => _lowerFocus('extras', f),
            child: ListView.builder(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              padding: const EdgeInsets.only(left: NgMovieLayout.left, right: NgMovieLayout.right, top: 12),
              itemExtent: NgEpisodeCard.pitch,
              itemCount: widget.extras!.previews.length,
              itemBuilder: (context, i) {
                final e = widget.extras!.previews[i];
                return Align(
                  alignment: Alignment.topLeft,
                  child: NgEpisodeCard(
                    key: ValueKey('ng-extra-${e.id}'),
                    episode: e,
                    peek: false,
                    onPressed: () => widget.extras!.play(context, e),
                  ),
                );
              },
            ),
          ),
        ),
      ],
      if (_relatedShown(size)) ...[
        AnimatedPositioned(
          duration: NgKit.debugFreezeMotion ? Duration.zero : const Duration(milliseconds: 260),
          curve: NgKit.ease,
          key: const ValueKey('related-title'),
          left: NgMovieLayout.left,
          top: _relatedTitleTop(size, tokens),
          child: NgRowTitle(t.ng.s3c.detail.moreLikeThis),
        ),
        AnimatedPositioned(
          duration: NgKit.debugFreezeMotion ? Duration.zero : const Duration(milliseconds: 260),
          curve: NgKit.ease,
          key: const ValueKey('related'),
          left: 0,
          top: _relatedTitleTop(size, tokens) + 38 - 12 /* R12 G8: 8 dp more room for the focus ring under the title */,
          width: size.width,
          height: tokens.posterSize.height + 46 + 24 + 8,
          child: Focus(
            skipTraversal: true,
            canRequestFocus: false,
            onFocusChange: (f) => _lowerFocus('related', f),
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              padding: const EdgeInsets.only(left: NgMovieLayout.left, right: NgMovieLayout.right, top: 12),
              itemCount: _c.related.length,
              separatorBuilder: (_, _) => SizedBox(width: tokens.cardGap),
              itemBuilder: (context, i) => NgRelatedPoster(
                item: _c.related[i],
                index: i,
                onOpen: () => widget.actions.openItem(context, _c.related[i]),
              ),
            ),
          ),
        ),
      ],
    ];
  }

  Widget _titleArt(BuildContext context, NgTokens tokens) {
    final item = _c.item;
    final titleStyle = NgKit.text(34, 38, tokens.textPrimary, weight: FontWeight.w700).copyWith(letterSpacing: -0.34);
    final title = Text(
      ngTitleLines(item.displayTitle, titleStyle, NgMovieLayout.titleWidth),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: titleStyle,
    );
    final logo = item.clearLogoPath;
    if (logo == null || logo.isEmpty || !NgDetailPrefs.titleLogos()) return title;
    final provider = ngArtProvider(
      context,
      path: logo,
      serverId: item.serverId,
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

  /// The More panel's subtitle ("2020–2023 · Show · 4 seasons") and the entries the pills already offer.
  NgMoreInfo _moreInfo() {
    final s = t.ng.s3c.detail;
    final item = _c.item;
    final seasons = _c.seasons.where((x) => (x.index ?? 1) > 0).length;
    return NgMoreInfo(
      subtitle: [
        ?_yearRange(item),
        s.kindShow,
        if (seasons > 0) seasons == 1 ? s.oneSeason : s.seasons(n: seasons),
      ].join(NgCaptions.separator),
      userRating: item.userRating,
      onPage: {if (_c.trailer != null) 'play_trailer'},
    );
  }

  List<String> _facts() {
    final item = _c.item;
    final s = t.ng.s3c.detail;
    final seasons = _c.seasons.where((x) => (x.index ?? 1) > 0).length;
    final years = _yearRange(item);
    final pct = ngAudiencePercent(item);
    return [
      ?years,
      if ((item.contentRating ?? '').isNotEmpty) item.contentRating!,
      if (seasons > 0) seasons == 1 ? s.oneSeason : s.seasons(n: seasons),
      ?(item.genres ?? const []).firstOrNull,
      if (pct != null) s.audience(pct: pct),
      ...ngScoreFacts(_c.scores),
    ];
  }

  /// "2020 to 2023" when the last episode aired in another year, else the first year.
  String? _yearRange(MediaItem show) {
    final from = show.year;
    if (from == null) return null;
    final last = _c.seasons.map((s) => s.year).whereType<int>().fold<int>(from, math.max);
    return last > from ? t.ng.s3c.detail.yearRange(from: '$from', to: '$last') : '$from';
  }

  /// How many characters of the Play tile's second line fit in its 320 dp (a 13 dp line).
  static const int _playSubtitleChars = 36;

  static String _fitTitle(String title, int room) =>
      title.length <= room ? title : '${title.substring(0, math.max(1, room - 1)).trimRight()}…';

  /// "3 watched · E4 to E6 in 4K": how much of the season is watched, and which episodes are in the best quality
  /// when only some are.
  String _seasonFacts(List<MediaItem> eps) {
    final s = t.ng.s3c.detail;
    final watched = eps.where((e) => e.isWatched).length;
    final facts = <String>[if (watched > 0) s.watchedCount(n: watched)];
    final resolutions = [for (final e in eps) NgTitleFormat.of(e).resolution];
    final best = resolutions.whereType<NgResolution>().fold<NgResolution?>(
      null,
      (b, r) => b == null || r.index < b.index ? r : b,
    );
    if (best != null) {
      final inBest = [
        for (var i = 0; i < eps.length; i++)
          if (resolutions[i] == best) eps[i].index ?? i + 1,
      ];
      if (best != NgResolution.fullHd && inBest.isNotEmpty && inBest.length < eps.length) {
        final res = ngResolutionWord(best);
        facts.add(
          inBest.length == 1
              ? s.episodeIn(e: inBest.first, res: res)
              : s.episodesIn(from: inBest.first, to: inBest.last, res: res),
        );
      }
    }
    return facts.join(NgCaptions.separator);
  }

  /// The best picture and sound among the loaded episodes ("4K", "Dolby Vision", "Atmos").
  List<String> _badges(List<MediaItem>? eps) {
    NgCopyFormat? best;
    for (final e in eps ?? const <MediaItem>[]) {
      for (final v in e.mediaVersions ?? const []) {
        final f = NgCopyFormat.of(v, libraryTitle: e.libraryTitle);
        if (best == null || (f.resolution?.index ?? 99) < (best.resolution?.index ?? 99)) best = f;
      }
    }
    final b = best;
    if (b == null || b.resolution == null) return const [];
    return [
      ?ngQuietResolutionWord(b.resolution!),
      if (b.dynamicRange == NgDynamicRange.dolbyVision)
        'Dolby Vision'
      else if (b.dynamicRange == NgDynamicRange.hdr)
        'HDR10',
      if (b.atmos) 'Atmos' else if (b.dtsX) 'DTS:X',
    ];
  }

  Widget _actions(BuildContext context) {
    final s = t.ng.s3c.detail;
    final next = _c.nextEpisode;
    final String title;
    final String subtitle;
    if (next == null) {
      title = s.play;
      subtitle = '';
    } else {
      final resume = (next.viewOffsetMs ?? 0) > 0 && !next.isWatched;
      final sn = next.parentIndex ?? 1;
      final en = next.index ?? 1;
      title = resume ? s.resumeEpisode(s: sn, e: en) : s.playEpisode(s: sn, e: en);
      final f = NgTitleFormat.of(next);
      // A long episode name is cut, never the quality that follows it.
      // 1080p stays silent (Nick: only 4K, HD below 1080p, SD and 3D are named).
      final quality = f.resolution == null || f.resolution == NgResolution.fullHd
          ? ''
          : ngResolutionWord(f.resolution!);
      final room = _playSubtitleChars - (quality.isEmpty ? 0 : NgCaptions.separator.length + quality.length);
      subtitle = [_fitTitle(next.title ?? '', room), quality].where((x) => x.isNotEmpty).join(NgCaptions.separator);
    }
    final progress = next == null ? null : NgCaptions.progress(next);
    // As wide as "Play S2 E4" and the episode name need, up to 320 (no sound format to protect here).
    final width = ngPlayTileSizes([(title: title, subtitle: subtitle, tag: null)], maxWidth: 320).widths.first;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        NgPlayTile(
          title: title,
          subtitle: subtitle,
          width: width,
          height: NgShowLayout.mainRow,
          primary: true,
          roomy: true,
          resume: progress,
          focusNode: _playNode,
          autofocus: true,
          underlay: ngDetailUnderlay,
          onPressed: next == null ? null : () => widget.actions.playEpisode(context, next),
        ),
        const SizedBox(width: 12),
        if (next != null && (next.viewOffsetMs ?? 0) > 0 && !next.isWatched) ...[
          NgPill(
            label: s.startOver,
            icon: 'restart',
            underlay: ngDetailUnderlay,
            height: NgShowLayout.mainRow,
            onPressed: () => widget.actions.playFromStart(context, next),
          ),
          const SizedBox(width: ngDetailPillGap),
        ],
        if (_c.trailer != null) ...[
          NgPill(
            label: s.trailer,
            icon: 'trailer',
            underlay: ngDetailUnderlay,
            height: NgShowLayout.mainRow,
            onPressed: () => widget.actions.playTrailer(context, _c.trailer!),
          ),
          const SizedBox(width: ngDetailPillGap),
        ],
        if (next != null) ...[
          NgAudioSubsPill(
            item: next,
            actions: widget.actions,
            underlay: ngDetailUnderlay,
            height: NgShowLayout.mainRow,
          ),
          const SizedBox(width: ngDetailPillGap),
        ],
        Builder(
          builder: (pillContext) => NgPill(
            label: s.more,
            icon: 'more',
            underlay: ngDetailUnderlay,
            height: NgShowLayout.mainRow,
            onPressed: () => widget.actions.showMenu(pillContext),
          ),
        ),
      ],
    );
  }

  /// The season tabs (or the Season pill when there are many); the season facts follow them on the same line, over
  /// the flat part of the page.
  Widget _tabs(NgTokens tokens, String? facts) {
    return NgSeasonSwitcher(
      seasons: _c.seasons,
      selected: _c.seasonIndex,
      tabNode: (season) => _tabNode(season.globalKey),
      pillNode: _seasonPillNode,
      onSelected: _c.selectSeason,
      onOpen: () => unawaited(widget.actions.openSeason(context, _c)),
      trailing: [
        if (facts != null && facts.isNotEmpty) ...[
          const SizedBox(width: 28),
          Text(
            facts,
            key: const ValueKey('facts'),
            maxLines: 1,
            softWrap: false,
            style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500, tabular: true),
          ),
        ],
      ],
    );
  }

  Widget _episodeRow(BuildContext context, MediaItem season, List<MediaItem> eps, Size size) {
    final scroll = _episodeScroll(season, eps);
    return Focus(
      skipTraversal: true,
      canRequestFocus: false,
      onFocusChange: (f) {
        if (mounted && f != _episodeFocused) setState(() => _episodeFocused = f);
      },
      onKeyEvent: (node, event) {
        // Up from the row goes to the chosen season's tab, wherever the focused card is.
        if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowUp) {
          final tab = NgSeasonSwitcher.picker(_c.seasons) ? _seasonPillNode : _tabNodes[season.globalKey];
          if (tab != null) {
            tab.requestFocus();
            return KeyEventResult.handled;
          }
        }
        return KeyEventResult.ignored;
      },
      child: ListenableBuilder(
        listenable: scroll,
        builder: (context, _) {
          final offset = scroll.hasClients ? scroll.offset : scroll.initialScrollOffset;
          return ListView.builder(
            controller: scroll,
            scrollDirection: Axis.horizontal,
            clipBehavior: Clip.none,
            padding: const EdgeInsets.only(left: NgMovieLayout.left, right: NgMovieLayout.right, top: 12),
            itemExtent: NgEpisodeCard.pitch,
            itemCount: eps.length,
            itemBuilder: (context, i) {
              final x = NgMovieLayout.left + i * NgEpisodeCard.pitch - offset;
              final e = eps[i];
              return Align(
                alignment: Alignment.topLeft,
                child: Opacity(
                  opacity: x < NgMovieLayout.left - 1 ? .55 : 1,
                  child: widget.actions.decorate(
                    context,
                    e,
                    Builder(
                      builder: (cardContext) => NgEpisodeCard(
                        key: ValueKey('ng-episode-${e.globalKey}'),
                        episode: e,
                        peek: x < NgMovieLayout.left - 1,
                        onPressed: () => unawaited(_openEpisode(e)),
                        onMenu: () => widget.actions.showMenu(cardContext),
                      ),
                    ),
                    more: NgMoreInfo(
                      subtitle: [
                        _c.item.displayTitle,
                        NgSeasonStrings.shortEpisode(e.parentIndex ?? season.index ?? 1, e.index ?? i + 1),
                      ].join(NgCaptions.separator),
                      userRating: e.userRating,
                      onPage: const <String>{'details'},
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }

  /// OK on an episode card opens its page; its watched state may have changed there.
  Future<void> _openEpisode(MediaItem e) async {
    final changed = await widget.actions.openEpisode(context, e);
    if (changed && mounted) await _c.refreshSeason();
  }
}
