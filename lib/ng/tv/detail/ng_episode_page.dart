import 'ng_title_shortcuts.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../utils/media_copy_label.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../core/detail/ng_detail_prefs.dart';
import '../../core/detail/ng_episode_controller.dart';
import '../../core/detail/ng_play_rule.dart';
import '../../core/detail/ng_versions.dart';
import '../home/ng_captions.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../onboarding/ng_onb_page.dart';
import '../parts/ng_fit_lines.dart';
import '../theme/ng_tokens.dart';
import '../widgets/ng_surfaces.dart' show NgFormatTag;
import 'ng_detail_actions.dart';
import 'ng_compare_sheet.dart';
import 'ng_detail_backdrop.dart';
import 'ng_detail_parts.dart';
import 'ng_detail_scroll.dart';
import 'ng_tracks_line.dart';
import 'ng_detail_scrim.dart';
import 'ng_more_panel.dart';
import 'ng_version_pick.dart';
import 'ng_movie_page.dart';
import '../kit/ng_look_ahead.dart';
import '../kit/ng_row_hold.dart';
import 'ng_detail_title.dart';

/// English strings of the episode page (to be moved to i18n). The Play tiles' own words come from the shared
/// Strings of this page: ng.s3c.episode in the i18n files (English fallbacks).
abstract final class NgEpisodeStrings {
  static String get play => t.ng.s3c.episode.play;
  static String get goToShow => t.ng.s3c.episode.goToShow;
  static String get watched => t.ng.s3c.episode.watched;
  static String get markWatched => t.ng.s3c.episode.markWatched;
  static String get more => t.ng.s3c.episode.more;
  static String get moreFromSpecials => t.ng.s3c.episode.moreFromSpecials;
  static String get moreFromSeason => t.ng.s3c.episode.moreFromSeason;
  static String seasonEpisode(int season, int episode) =>
      t.ng.s3c.episode.seasonEpisode(season: season, episode: episode);
  static String episodeOnly(int episode) => t.ng.s3c.episode.episodeOnly(episode: episode);
  static String shortEpisode(int season, int episode) =>
      t.ng.s3c.episode.shortEpisode(season: season, episode: episode);
  static String minutes(int n) => t.ng.s3c.episode.minutes(n: n);
  static String moreFrom(int season) => t.ng.s3c.episode.moreFrom(season: season);
}

/// Board positions of the episode page (det-02, 960 x 540 dp) from the left and top.
abstract final class NgEpisodeLayout {
  /// The episode title 46/48 ends here (its line box is y 64 to 112 on the board).
  static const double titleBottom = 112;
  static const double titleWidth = 520;
  static const double metaTop = 124;
  static const double synopsisTop = 150;
  static const double tilesTop = 230;

  /// Go to show starts 22 after the last tile (x 450 on the board).
  static const double tilesToPills = 22;

  /// The room the three pills need beside the tiles; wider tile rows put the pills on their own row.
  static const double pillsRoom = 560;

  /// Start over (and its gap) beside them while the episode is in progress.
  static const double startOverRoom = 124;
  static const double rowTitleTop = 316;
  static const double cardsTop = 342;

  /// The cast row sits on the bottom edge on a tall canvas, as on the show page (its photos end 16 above it).
  static const double castFromBottom = 107;
  static const double castTitleFromBottom = 135;
  static const double castMinHeight = 640;

  /// The board is 540 high; on a taller canvas without a cast row the content block sits half the spare room lower
  /// (up to this much) instead of leaving the bottom of the page empty.
  static const double maxCentreShift = 110;
}

/// The NG episode page (det-02): the detail hero with the episode's still, its title, the show and episode facts
/// with the quality tags, a two-line synopsis; one Play tile per version (the movie rule: best first, 3D last
/// and never chosen by itself) with Go to show, Watched and More beside them; the season's other episodes under
/// "More from Season N".
class NgEpisodePage extends StatefulWidget {
  const NgEpisodePage({super.key, required this.controller, required this.actions});

  final NgEpisodeController controller;
  final NgDetailActions actions;

  @override
  State<NgEpisodePage> createState() => _NgEpisodePageState();
}

class _NgEpisodePageState extends State<NgEpisodePage> {
  final Map<String, FocusNode> _tileNodes = {};
  final FocusNode _pageNode = FocusNode(debugLabel: 'ng-episode');
  final ScrollController _moreScroll = ScrollController();
  final ScrollController _castScroll = ScrollController();
  final FocusNode _playNode = FocusNode(debugLabel: 'ng-episode-play');
  late final NgDetailScrimController _scrim = NgDetailScrimController(
    primary: () {
      final start = _start();
      return start == null ? _playNode : _tileNodes[start.key];
    },
  );
  String? _startKey;
  int? _savedVersion;
  NgPlayRule? _titleRule;
  bool _userMoved = false;

  NgEpisodeController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _c.addListener(_onController);
    _startKey = _start()?.key;
    unawaited(
      widget.actions.savedVersion(_c.item).then((index) {
        if (!mounted || index == null) return;
        _savedVersion = index;
        _onController();
      }),
    );
    unawaited(
      widget.actions.playRule(_c.item).then((rule) {
        if (!mounted || rule == null) return;
        _titleRule = rule;
        _onController();
      }),
    );
  }

  @override
  void dispose() {
    _c.removeListener(_onController);
    for (final n in _tileNodes.values) {
      n.dispose();
    }
    _pageNode.dispose();
    _playNode.dispose();
    _scrim.dispose();
    _moreScroll.dispose();
    _castScroll.dispose();
    super.dispose();
  }

  /// The tile Play starts on, as on the movie page.
  NgVersionOption? _start() {
    final saved = _savedVersion;
    final last = saved == null
        ? null
        : _c.options.where((o) => o.copy.globalKey == _c.item.globalKey && o.mediaIndex == saved).firstOrNull;
    return ngStartOptionFor(_c.options, rule: _titleRule ?? NgDetailPrefs.playRule(), lastKey: last?.key);
  }

  void _onController() {
    if (!mounted) return;
    setState(() {});
    final start = _start()?.key;
    if (start != _startKey) {
      _startKey = start;
      if (!_userMoved && start != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !_userMoved) _tileNodes[start]?.requestFocus();
        });
      }
    }
  }

  FocusNode _nodeFor(String key) => _tileNodes.putIfAbsent(key, () => FocusNode(debugLabel: 'tile $key'));

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _pageNode,
      skipTraversal: true,
      onKeyEvent: (node, event) {
        if (event is KeyDownEvent) _userMoved = true;
        return KeyEventResult.ignored;
      },
      child: LayoutBuilder(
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
                      child: NgDetailBackdrop(
                        item: _c.item,
                        size: size,
                        // Hide spoilers: an unwatched episode's own still, standing in as the backdrop, is blurred.
                        blurArt:
                            ngHideSpoiler(_c.item) &&
                            ngDetailBackdropPath(_c.item, size) == _c.item.thumbPath &&
                            (_c.item.thumbPath ?? '').isNotEmpty,
                      ),
                    ),
                    Positioned.fill(child: NgDetailScrimLayer(controller: _scrim)),
                    Positioned.fill(child: _content(context, size, tokens)),
                    const Positioned(right: NgMovieLayout.right, top: 27, child: NgClock()),
                  ],
                ),
              ),
            ),
            more: _moreInfo(),
          );
        },
      ),
    );
  }

  NgMoreInfo _moreInfo() {
    final item = _c.item;
    final s = _c.seasonNumber;
    final e = _c.episodeNumber;
    return NgMoreInfo(
      subtitle: [
        ?_c.showTitle,
        if (s != null && e != null) NgEpisodeStrings.shortEpisode(s, e),
      ].join(NgCaptions.separator),
      versionPicks: ngVersionPicks(context, _c.options, _start()),
      userRating: item.userRating,
      onPage: const {'watch', 'unwatch', 'details', 'series'},
    );
  }

  static bool _sharesResolution(List<NgVersionOption> options, NgVersionOption o) =>
      !o.stereo3d && options.where((x) => !x.stereo3d && x.resolutionWord == o.resolutionWord).length > 1;

  Widget _content(BuildContext context, Size size, NgTokens tokens) {
    final item = _c.item;
    final options = _c.options;
    final start = _start();
    final room = size.width - NgMovieLayout.controlLeft - NgMovieLayout.right;

    // Keep every version reachable at its own width, best first.
    final labels = [
      for (final o in options)
        ngTileLabels(
          o,
          server: copyServerName(context, o.copy),
          single: options.length == 1,
          resume: o.progress != null,
          sharedResolution: _sharesResolution(options, o),
        ),
    ];
    final count = options.length;
    final shownLabels = labels;
    final sizes = count == 0
        ? (widths: const <double>[184], height: NgMovieLayout.mainRow, subtitleLines: 1)
        : ngPlayTileSizes(shownLabels);
    var tilesWidth = 0.0;
    for (final (i, w) in sizes.widths.indexed) {
      tilesWidth += w + (i > 0 ? NgMovieLayout.tileGap : 0);
    }
    final inline =
        tilesWidth +
            NgEpisodeLayout.tilesToPills +
            NgEpisodeLayout.pillsRoom +
            (start?.progress != null ? NgEpisodeLayout.startOverRoom : 0) <=
        room;
    // The capsules are the movie page's 40 high (the old tiles were 56): what sits under them moves up, or down
    // when the pills take their own (34 high) row.
    final below = NgMovieLayout.mainRow - 56 + (inline ? 0 : NgMovieLayout.subRow + ngDetailPillGap);

    final tiles = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (count == 0)
          NgPlayTile(
            title: NgEpisodeStrings.play,
            subtitle: copyServerName(context, item) ?? '',
            focusNode: _playNode,
            autofocus: true,
            underlay: ngDetailUnderlay,
            roomy: true,
            primary: true,
            height: NgMovieLayout.mainRow,
            focusScale: ngTileFocusScale(184, tokens.focus.buttonScale, gap: NgMovieLayout.tileGap),
            onPressed: () => widget.actions.playEpisode(context, item),
          ),
        for (var i = 0; i < count; i++) ...[
          if (i > 0) const SizedBox(width: NgMovieLayout.tileGap),
          NgPlayTile(
            key: ValueKey('ng-tile-${options[i].key}'),
            title: shownLabels[i].title,
            subtitle: shownLabels[i].subtitle,
            tag: shownLabels[i].tag,
            stereo3d: options[i].stereo3d,
            resume: options[i].progress,
            focusNode: _nodeFor(options[i].key),
            autofocus: options[i].key == start?.key,
            underlay: ngDetailUnderlay,
            roomy: true,
            focusScale: ngTileFocusScale(sizes.widths[i], tokens.focus.buttonScale, gap: NgMovieLayout.tileGap),
            width: sizes.widths[i],
            height: NgMovieLayout.mainRow,
            primary: options[i].key == start?.key,
            onPressed: () => widget.actions.play(context, options[i]),
          ),
        ],
      ],
    );
    final pills = _pills(context, tokens, inline ? NgMovieLayout.mainRow : NgMovieLayout.subRow);
    final others = _c.others;
    final castShown = _c.people.isNotEmpty && size.height >= NgEpisodeLayout.castMinHeight;
    // Without a cast row the block is centred on a tall canvas; with one the cast row takes the bottom edge.
    final dy = castShown ? 0.0 : ((size.height - 540) / 2).clamp(0.0, NgEpisodeLayout.maxCentreShift).toDouble();
    final titleStyle = NgKit.text(34, 38, tokens.textPrimary, weight: FontWeight.w700).copyWith(
      letterSpacing: -0.34,
      shadows: const [Shadow(color: Color(0x66000000), blurRadius: 10, offset: Offset(0, 2))],
    );
    final titleWidth = math.min(NgEpisodeLayout.titleWidth, size.width - 2 * NgMovieLayout.left);
    // The focused episode can also show two lines of plot under its title and runtime.
    final bottom = NgEpisodeLayout.cardsTop + below + dy + NgEpisodeCard.size.height + 96;
    final height = others.isEmpty
        ? size.height
        : math.max(size.height, bottom + (castShown ? NgEpisodeLayout.castTitleFromBottom : 0));
    return NgDetailScroll(
      height: height,
      focusOffset: 0,
      children: [
        Positioned(
          key: const ValueKey('title'),
          left: NgMovieLayout.left,
          top: dy,
          height: NgEpisodeLayout.titleBottom,
          width: titleWidth,
          child: Align(alignment: Alignment.bottomLeft, child: _title(tokens, titleStyle, titleWidth)),
        ),
        Positioned(
          key: const ValueKey('meta'),
          left: NgMovieLayout.left,
          top: NgEpisodeLayout.metaTop + dy,
          right: NgMovieLayout.right,
          child: Align(
            alignment: Alignment.centerLeft,
            child: NgFactsLine(
              _facts(),
              badges: {if ((item.contentRating ?? '').isNotEmpty) _facts().length - (item.year != null ? 2 : 1)},
              trailing: _badges(start),
            ),
          ),
        ),
        if ((item.summary ?? '').isNotEmpty && !ngHideSpoiler(item))
          Positioned(
            key: const ValueKey('synopsis'),
            left: NgMovieLayout.left,
            top: NgEpisodeLayout.synopsisTop + dy,
            width: NgMovieLayout.synopsisWidth,
            child: NgFitLines(item.summary!, maxLines: 2, style: NgKit.text(12.5, 18, tokens.textBody)),
          ),
        // The quiet audio and subtitles line, in the gap under the synopsis (two lines at most).
        Positioned(
          key: const ValueKey('tracks'),
          left: NgMovieLayout.left,
          top: NgEpisodeLayout.synopsisTop + dy + ((item.summary ?? '').isNotEmpty && !ngHideSpoiler(item) ? 46 : 0),
          right: NgMovieLayout.right,
          child: NgTracksLine(item: start?.copy ?? item, actions: widget.actions, mediaIndex: start?.mediaIndex),
        ),
        Positioned(
          key: const ValueKey('tiles'),
          right: NgMovieLayout.right,
          left: NgMovieLayout.controlLeft,
          top: NgEpisodeLayout.tilesTop + dy,
          child: _scrim.markAction(
            'tiles',
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (inline) tiles else Flexible(child: NgTitleActionStrip(child: tiles)),
                if (inline) ...[const SizedBox(width: NgEpisodeLayout.tilesToPills), Flexible(child: pills)],
              ],
            ),
          ),
        ),
        if (!inline)
          Positioned(
            key: const ValueKey('pills'),
            right: NgMovieLayout.right,
            left: NgMovieLayout.controlLeft,
            top: NgEpisodeLayout.tilesTop + dy + NgMovieLayout.mainRow + ngDetailPillGap,
            child: _scrim.markAction('pills', pills),
          ),
        if (others.isNotEmpty) ...[
          Positioned(
            key: const ValueKey('more-title'),
            left: NgMovieLayout.left,
            top: NgEpisodeLayout.rowTitleTop + below + dy,
            child: NgRowTitle(_moreTitle()),
          ),
          Positioned(
            key: const ValueKey('more'),
            left: 0,
            top: NgEpisodeLayout.cardsTop + below - 12 + dy,
            width: size.width,
            height: NgEpisodeCard.size.height + 54 + 24,
            child: _moreRow(context, others),
          ),
        ],
        if (castShown) ...[
          Positioned(
            key: const ValueKey('cast-title'),
            left: NgMovieLayout.left,
            top: height - NgEpisodeLayout.castTitleFromBottom,
            child: NgRowTitle(t.ng.s3c.detail.cast),
          ),
          Positioned(
            key: const ValueKey('cast'),
            left: 0,
            top: height - NgEpisodeLayout.castFromBottom,
            width: size.width,
            height: NgPersonTile.photo + 5 + 30 + 8,
            child: NgRowHold(
              child: NgCastRow(
                people: _c.people,
                serverId: item.serverId,
                controller: _castScroll,
                canvasWidth: size.width,
                onOpen: (p) => widget.actions.openPerson(context, item, p),
              ),
            ),
          ),
        ],
      ],
    );
  }

  /// The title: the show's clear logo with the episode's name under it (as the show page names the show), else the
  /// text title. Nothing is drawn until the show has answered whether it has a logo, so the text never turns into
  /// the logo.
  Widget _title(NgTokens tokens, TextStyle titleStyle, double width) {
    final item = _c.item;
    final show = _c.show;
    final name = item.title ?? item.displayTitle;
    final text = Text(
      ngTitleLines(name, titleStyle, width),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: titleStyle,
    );
    final hasLogo = show != null && (show.clearLogoPath ?? '').isNotEmpty && NgDetailPrefs.titleLogos();
    final title = NgDetailTitle(
      item: show ?? item,
      ready: _c.loadedFull && _c.familyLoaded,
      text: text,
      box: NgMovieLayout.logoBox,
    );
    if (!hasLogo) return title;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        title,
        const SizedBox(height: 8),
        Text(
          key: const ValueKey('episode-name'),
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: NgKit.text(18, 24, tokens.textPrimary, weight: FontWeight.w600),
        ),
      ],
    );
  }

  String _moreTitle() {
    final n = _c.seasonNumber;
    if (n == null) return NgEpisodeStrings.moreFromSeason;
    return n == 0 ? NgEpisodeStrings.moreFromSpecials : NgEpisodeStrings.moreFrom(n);
  }

  /// "Ted Lasso · Season 2 · Episode 4 · 30 min · TV-MA · 2021".
  List<String> _facts() {
    final item = _c.item;
    final s = _c.seasonNumber;
    final e = _c.episodeNumber;
    final show = _c.showTitle;
    return [
      if (show != null && show.isNotEmpty) show,
      if (s != null && s > 0 && e != null)
        NgEpisodeStrings.seasonEpisode(s, e)
      else if (e != null)
        NgEpisodeStrings.episodeOnly(e),
      if (item.durationMs != null) NgEpisodeStrings.minutes((item.durationMs! / 60000).round()),
      if ((item.contentRating ?? '').isNotEmpty) item.contentRating!,
      if (item.year != null) '${item.year}',
    ];
  }

  /// The picture and sound badges after the facts, as on the movie page: resolution, range and audio of the copy
  /// Play starts.
  List<Widget> _badges(NgVersionOption? o) {
    if (o == null) return const [];
    final audio = o.version == null ? null : ngAudioWords(o.version!);
    final range = ngRangeWord(o.format, o.version);
    final quietRange = range?.toUpperCase() == 'SDR' ? null : range;
    final words = [o.stereo3d ? '3D' : o.quietResolutionWord, quietRange, audio];
    return [
      for (final w in words)
        if (w != null && w.isNotEmpty) NgFormatTag(label: w, accent: w == '4K'),
    ];
  }

  Widget _pills(BuildContext context, NgTokens tokens, double height) {
    final show = _c.show;
    final watched = _c.watched;
    final resuming = _start();
    final pills = <Widget>[
      if (resuming != null && resuming.progress != null)
        NgPill(
          label: t.ng.s3c.detail.startOver,
          icon: 'restart',
          underlay: ngDetailUnderlay,
          height: height,
          onPressed: () => widget.actions.playFromStart(context, resuming.copy, mediaIndex: resuming.mediaIndex),
        ),
      if (show != null)
        NgPill(
          label: NgEpisodeStrings.goToShow,
          icon: 'tv',
          underlay: ngDetailUnderlay,
          height: height,
          onPressed: () => widget.actions.openItem(context, show),
        ),
      NgPill(
        label: watched ? NgEpisodeStrings.watched : NgEpisodeStrings.markWatched,
        icon: watched ? 'check' : 'eye',
        iconColor: watched ? tokens.watched : null,
        chosen: watched,
        underlay: ngDetailUnderlay,
        height: height,
        onPressed: () => unawaited(_toggleWatched(context, !watched)),
      ),
      if (_c.options.length > 1)
        NgPill(
          label: t.ng.s3c.detail.compare,
          icon: 'layers',
          underlay: ngDetailUnderlay,
          height: height,
          onPressed: () => unawaited(
            showNgCompareSheet(
              context,
              item: _c.item,
              options: _c.options,
              focusKey: resuming?.key,
              onPlay: (option) => widget.actions.play(context, option),
            ),
          ),
        ),
      if (resuming != null)
        NgAudioSubsPill(
          item: resuming.copy,
          actions: widget.actions,
          mediaIndex: resuming.mediaIndex,
          underlay: ngDetailUnderlay,
          height: height,
        ),
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          NgTitleShortcuts(item: _c.item, height: height),
          Builder(
            builder: (pillContext) => NgPill(
              label: NgEpisodeStrings.more,
              icon: 'more',
              underlay: ngDetailUnderlay,
              height: height,
              onPressed: () => widget.actions.showMenu(pillContext),
            ),
          ),
        ],
      ),
    ];
    return NgTitleActionStrip(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (i, p) in pills.indexed) ...[if (i > 0) const SizedBox(width: ngDetailPillGap), p],
        ],
      ),
    );
  }

  Future<void> _toggleWatched(BuildContext context, bool watched) async {
    final item = _c.item;
    _c.applyWatched(watched);
    await widget.actions.setWatched(context, [item], watched);
  }

  Widget _moreRow(BuildContext context, List<MediaItem> others) {
    return ListenableBuilder(
      listenable: _moreScroll,
      builder: (context, _) {
        final offset = _moreScroll.hasClients ? _moreScroll.offset : 0.0;
        return ClipRect(
          clipper: NgLeadClip(NgMovieLayout.left - 8),
          child: NgLookAhead(
            leftInset: NgMovieLayout.left,
            child: ListView.builder(
              controller: _moreScroll,
              scrollDirection: Axis.horizontal,
              clipBehavior: Clip.none,
              padding: const EdgeInsets.only(left: NgMovieLayout.left, right: NgMovieLayout.right, top: 12),
              itemExtent: NgEpisodeCard.pitch,
              itemCount: others.length,
              itemBuilder: (context, i) {
                final x = NgMovieLayout.left + i * NgEpisodeCard.pitch - offset;
                final e = others[i];
                final peek = x < NgMovieLayout.left - 1;
                return Align(
                  alignment: Alignment.topLeft,
                  child: Opacity(
                    opacity: peek ? .55 : 1,
                    child: NgEpisodeCard(
                      key: ValueKey('ng-episode-${e.globalKey}'),
                      episode: e,
                      peek: peek,
                      onPressed: () => unawaited(widget.actions.openEpisode(context, e)),
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }
}
