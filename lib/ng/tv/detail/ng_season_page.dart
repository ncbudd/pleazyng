import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../utils/media_image_helper.dart';
import '../../core/detail/ng_detail_controller.dart';
import '../../core/detail/ng_detail_prefs.dart';
import '../../core/media/ng_format.dart';
import '../home/ng_captions.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_pressable.dart';
import '../onboarding/ng_onb_page.dart';
import '../parts/ng_art.dart';
import '../parts/ng_fit_lines.dart';
import '../parts/ng_logo_glow.dart';
import '../theme/ng_tokens.dart';
import 'ng_detail_actions.dart';
import 'ng_detail_parts.dart';
import 'ng_detail_scrim.dart';
import 'ng_detail_states.dart';
import 'ng_more_panel.dart';
import 'ng_movie_page.dart';
import 'ng_season_picker.dart';

/// Strings of this page: ng.s3c.season in the i18n files (English fallbacks).
abstract final class NgSeasonStrings {
  static String get specials => t.ng.s3c.season.specials;
  static String get play => t.ng.s3c.season.play;
  static String get shuffle => t.ng.s3c.season.shuffle;
  static String get markWatched => t.ng.s3c.season.markWatched;
  static String get markUnwatched => t.ng.s3c.season.markUnwatched;
  static String get watched => t.ng.s3c.season.watched;
  static String get keyOk => t.ng.s3c.season.keyOk;
  static String get hintPlays => t.ng.s3c.season.hintPlays;
  static String get keyRight => t.ng.s3c.season.keyRight;
  static String get hintMenu => t.ng.s3c.season.hintMenu;
  static String season(int n) => t.ng.s3c.season.season(n: n);
  static String playFrom(int episode) => t.ng.s3c.season.playFrom(episode: episode);
  static String minutes(int n) => t.ng.s3c.season.minutes(n: n);
  static String episodeName(int? number, String title) => number == null ? title : '$number · $title';
  static String shortEpisode(int season, int episode) => t.ng.s3c.season.shortEpisode(season: season, episode: episode);
}

/// Board positions of the season page (det-01, 960 x 540 dp) from the left and top; the fade and the hints hang
/// from the bottom of the canvas.
abstract final class NgSeasonLayout {
  static const double logoTop = 27;
  static const Size logoBox = Size(240, 30);
  static const double tabsLeft = NgMovieLayout.left - 6;
  static const double tabsTop = 84;

  /// The tabs scroll in what the pills leave.
  static const double tabsRight = 472;
  static const double pillsTop = 82;
  static const double listTop = 130;
  static const double rowHeight = 78;
  static const double rowPitch = 80;
  static const Size still = Size(110, 62);
  static const double textLeft = 132;

  /// The fade starts at y 430 on the board: 110 above the bottom edge.
  static const double fadeHeight = 110;

  /// The hint caps are y 493 to 511: 29 above the bottom edge.
  static const double hintsBottom = 29;
}

/// The NG season page (det-01): the show's blurred backdrop, its logo, the season tabs with Play from E{n},
/// Shuffle and Mark season watched on the right, and the season's episodes as full-width rows. Focus starts on
/// the next episode to watch, which rests on the second row slot with the one before it above.
class NgSeasonPage extends StatefulWidget {
  const NgSeasonPage({super.key, required this.controller, required this.actions});

  /// The SHOW's controller; [NgDetailController.seasonIndex] is the season on screen.
  final NgDetailController controller;
  final NgDetailActions actions;

  @override
  State<NgSeasonPage> createState() => _NgSeasonPageState();
}

class _NgSeasonPageState extends State<NgSeasonPage> {
  final Map<String, FocusNode> _tabNodes = {};
  final Map<String, FocusNode> _rowNodes = {};
  final FocusNode _seasonPillNode = FocusNode(debugLabel: 'ng-season-pill');

  /// Rows after the one the page opens on count as "below the action row" for the scrim; Back from one of them
  /// goes up to that opening row (this page's Play), and Back from there leaves.
  late final NgDetailScrimController _scrim = NgDetailScrimController(
    primary: () {
      final season = _c.season;
      final eps = season == null ? null : _episodesOf(season);
      return eps == null || eps.isEmpty ? null : _rowNode(eps[_startIndex(eps)]);
    },
    // The list is lazy: the opening row may have scrolled out and have no node in the tree. Scroll it back in.
    onStepUp: () {
      final season = _c.season;
      final eps = season == null ? null : _episodesOf(season);
      if (eps == null || eps.isEmpty) return;
      final start = _startIndex(eps);
      final node = _rowNode(eps[start]);
      // Bring the row on screen first (a built row off screen may not take focus), then focus it; when it still does
      // not land, leave the page instead: Back is never swallowed.
      final scroll = _scroll;
      if (scroll != null && scroll.hasClients) {
        scroll.jumpTo(math.min(_slotOffset(start), scroll.position.maxScrollExtent));
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        if (node.context != null) node.requestFocus();
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && !node.hasFocus) unawaited(Navigator.of(context).maybePop());
        });
        WidgetsBinding.instance.ensureVisualUpdate();
      });
      WidgetsBinding.instance.ensureVisualUpdate();
    },
  );

  /// Seasons marked watched or unwatched here, shown at once (the server call is the actions').
  final Map<String, bool> _marked = {};
  final math.Random _random = math.Random();
  ScrollController? _scroll;
  String? _scrollFor;

  NgDetailController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _c.addListener(_changed);
  }

  @override
  void dispose() {
    _c.removeListener(_changed);
    for (final n in _tabNodes.values) {
      n.dispose();
    }
    for (final n in _rowNodes.values) {
      n.dispose();
    }
    _seasonPillNode.dispose();
    _scrim.dispose();
    _scroll?.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  FocusNode _tabNode(MediaItem season) =>
      _tabNodes.putIfAbsent(season.globalKey, () => FocusNode(debugLabel: 'ng-season-tab ${season.id}'));

  FocusNode _rowNode(MediaItem episode) =>
      _rowNodes.putIfAbsent(episode.globalKey, () => FocusNode(debugLabel: 'ng-season-row ${episode.id}'));

  List<MediaItem>? _episodesOf(MediaItem season) {
    final eps = _c.episodesOf(season);
    final marked = _marked[season.globalKey];
    if (eps == null || marked == null) return eps;
    return [for (final e in eps) e.withWatchedFlag(marked)];
  }

  /// The next episode to watch: the show's next one when it is in this season, else the first unwatched, else
  /// the first.
  int _startIndex(List<MediaItem> eps) {
    final next = _c.nextEpisode;
    var i = next == null ? -1 : eps.indexWhere((e) => e.globalKey == next.globalKey && !e.isWatched);
    if (i < 0) i = eps.indexWhere((e) => !e.isWatched);
    return math.max(0, i);
  }

  /// The list offset that puts row [i] on the second slot (the first row stays on the first).
  static double _slotOffset(int i) => math.max(0, i - 1) * NgSeasonLayout.rowPitch;

  ScrollController _scrollOf(MediaItem season, List<MediaItem> eps) {
    final key = '${season.globalKey}/${eps.length}';
    if (_scrollFor == key && _scroll != null) return _scroll!;
    _scroll?.dispose();
    _scrollFor = key;
    _scroll = ScrollController(initialScrollOffset: _slotOffset(_startIndex(eps)));
    return _scroll!;
  }

  void _reveal(int i) {
    final scroll = _scroll;
    if (scroll == null || !scroll.hasClients) return;
    final target = math.min(_slotOffset(i), scroll.position.maxScrollExtent);
    if ((scroll.offset - target).abs() < 0.5) return;
    if (NgKit.debugFreezeMotion) {
      scroll.jumpTo(target);
    } else {
      unawaited(scroll.animateTo(target, duration: const Duration(milliseconds: 260), curve: NgKit.ease));
    }
  }

  void _focusRow(List<MediaItem> eps, int i) {
    if (i < 0 || i >= eps.length) return;
    final node = _rowNode(eps[i]);
    if (node.context != null) {
      node.requestFocus();
      return;
    }
    // The row is not built yet: bring it in, then focus it.
    final scroll = _scroll;
    if (scroll != null && scroll.hasClients) {
      scroll.jumpTo(math.min(_slotOffset(i), scroll.position.maxScrollExtent));
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && node.context != null) node.requestFocus();
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _markSeason(MediaItem season, bool watched) async {
    setState(() => _marked[season.globalKey] = watched);
    await widget.actions.setWatched(context, [season], watched);
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final tokens = NgTokens.of(context);
        final show = _c.item;
        final season = _c.season;
        final eps = season == null ? null : _episodesOf(season);
        return _scrim.wrap(
          ColoredBox(
            color: tokens.base,
            child: Stack(
              clipBehavior: Clip.hardEdge,
              children: [
                Positioned.fill(
                  child: NgDetailFrost(path: show.artPath, serverId: show.serverId),
                ),
                // The frost is already dark, so the scrim here is lighter than on the other pages.
                Positioned.fill(child: NgDetailScrimLayer(controller: _scrim, strength: .5)),
                if (season != null && eps != null && eps.isNotEmpty)
                  Positioned(
                    key: const ValueKey('episodes'),
                    left: 0,
                    top: NgSeasonLayout.listTop,
                    right: 0,
                    bottom: 0,
                    child: _list(context, season, eps, size),
                  ),
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: NgSeasonLayout.fadeHeight,
                  child: _DitherFade(color: NgKit.edgeInk),
                ),
                Positioned(
                  key: const ValueKey('title'),
                  left: NgMovieLayout.left,
                  top: NgSeasonLayout.logoTop,
                  width: math.min(NgMovieLayout.titleWidth, size.width - 2 * NgMovieLayout.left),
                  height: 32,
                  child: Align(alignment: Alignment.topLeft, child: _logo(context)),
                ),
                if (_c.seasons.isNotEmpty)
                  Positioned(
                    key: const ValueKey('tabs'),
                    left: NgSeasonLayout.tabsLeft,
                    top: NgSeasonLayout.tabsTop,
                    right: NgSeasonLayout.tabsRight,
                    child: _header('tabs', eps, _tabs()),
                  ),
                if (season != null)
                  Positioned(
                    key: const ValueKey('pills'),
                    right: NgMovieLayout.right,
                    top: NgSeasonLayout.pillsTop,
                    child: _header('pills', eps, _pills(context, season, eps ?? const [])),
                  ),
                Positioned(
                  key: const ValueKey('hints'),
                  left: NgMovieLayout.left,
                  bottom: NgSeasonLayout.hintsBottom,
                  child: NgKeyHints([
                    (NgSeasonStrings.keyOk, NgSeasonStrings.hintPlays),
                    (NgSeasonStrings.keyRight, NgSeasonStrings.hintMenu),
                  ]),
                ),
                const Positioned(right: NgMovieLayout.right, top: 27, child: NgClock()),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The tabs and the pills: Up does nothing, Down goes to the season's next episode.
  Widget _header(String id, List<MediaItem>? eps, Widget child) => _scrim.markAction(
    id,
    Focus(
      skipTraversal: true,
      canRequestFocus: false,
      onKeyEvent: (node, event) {
        final key = event.logicalKey;
        if (key == LogicalKeyboardKey.arrowUp) return KeyEventResult.handled;
        if (key == LogicalKeyboardKey.arrowDown) {
          if (event is KeyDownEvent && eps != null && eps.isNotEmpty) _focusRow(eps, _startIndex(eps));
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: child,
    ),
  );

  Widget _logo(BuildContext context) {
    final show = _c.item;
    final title = NgPageTitle(show.displayTitle);
    final logo = show.clearLogoPath;
    if (logo == null || logo.isEmpty || !NgDetailPrefs.titleLogos()) return title;
    final provider = ngArtProvider(
      context,
      path: logo,
      serverId: show.serverId,
      width: NgSeasonLayout.logoBox.width,
      height: NgSeasonLayout.logoBox.height,
      type: ImageType.logo,
    );
    if (provider == null) return title;
    return ConstrainedBox(
      constraints: BoxConstraints.loose(NgSeasonLayout.logoBox),
      child: NgLogoGlow(
        provider: provider,
        builder: (_) =>
            Image(image: provider, fit: BoxFit.contain, alignment: Alignment.topLeft, errorBuilder: (_, _, _) => title),
      ),
    );
  }

  Widget _tabs() {
    return NgSeasonSwitcher(
      seasons: _c.seasons,
      selected: _c.seasonIndex,
      tabNode: _tabNode,
      pillNode: _seasonPillNode,
      onSelected: _c.selectSeason,
    );
  }

  Widget _pills(BuildContext context, MediaItem season, List<MediaItem> eps) {
    final tokens = NgTokens.of(context);
    final has = eps.isNotEmpty;
    final next = has ? eps[_startIndex(eps)] : null;
    final allWatched = has && eps.every((e) => e.isWatched);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        NgPill(
          label: next == null ? NgSeasonStrings.play : NgSeasonStrings.playFrom(next.index ?? 1),
          icon: 'play',
          enabled: next != null,
          growFromRight: true,
          underlay: ngDetailUnderlay,
          onPressed: next == null ? null : () => widget.actions.playEpisode(context, next),
        ),
        const SizedBox(width: ngDetailPillGap),
        NgPill(
          label: NgSeasonStrings.shuffle,
          enabled: has,
          growFromRight: true,
          underlay: ngDetailUnderlay,
          onPressed: has ? () => widget.actions.playEpisode(context, eps[_random.nextInt(eps.length)]) : null,
        ),
        const SizedBox(width: ngDetailPillGap),
        NgPill(
          label: allWatched ? NgSeasonStrings.markUnwatched : NgSeasonStrings.markWatched,
          icon: 'check',
          iconColor: allWatched ? tokens.watched : null,
          enabled: has,
          growFromRight: true,
          underlay: ngDetailUnderlay,
          onPressed: has ? () => unawaited(_markSeason(season, !allWatched)) : null,
        ),
      ],
    );
  }

  Widget _list(BuildContext context, MediaItem season, List<MediaItem> eps, Size size) {
    final start = _startIndex(eps);
    final viewport = size.height - NgSeasonLayout.listTop;
    return ListView.builder(
      controller: _scrollOf(season, eps),
      physics: const NeverScrollableScrollPhysics(),
      // Room under the last row so it can rest on the second slot too, clear of the fade.
      padding: EdgeInsets.only(
        left: NgMovieLayout.left,
        right: NgMovieLayout.right,
        bottom: math.max(0, viewport - 2 * NgSeasonLayout.rowPitch),
      ),
      itemExtent: NgSeasonLayout.rowPitch,
      itemCount: eps.length,
      itemBuilder: (context, i) {
        final e = eps[i];
        final row = widget.actions.decorate(
          context,
          e,
          Builder(
            builder: (rowContext) => _SeasonEpisodeRow(
              key: ValueKey('ng-season-episode-${e.globalKey}'),
              episode: e,
              focusNode: _rowNode(e),
              autofocus: i == start,
              onFocused: () => _reveal(i),
              onPressed: () => widget.actions.playEpisode(context, e),
              onMenu: () => widget.actions.showMenu(rowContext),
              onUp: () => i == 0
                  ? (NgSeasonSwitcher.picker(_c.seasons) ? _seasonPillNode : _tabNodes[season.globalKey])
                        ?.requestFocus()
                  : _focusRow(eps, i - 1),
              onDown: () => _focusRow(eps, i + 1),
            ),
          ),
          more: NgMoreInfo(
            subtitle: [
              _c.item.displayTitle,
              NgSeasonStrings.shortEpisode(e.parentIndex ?? season.index ?? 1, e.index ?? i + 1),
            ].join(NgCaptions.separator),
            userRating: e.userRating,
            onPage: const <String>{},
          ),
        );
        return Padding(
          padding: const EdgeInsets.only(bottom: NgSeasonLayout.rowPitch - NgSeasonLayout.rowHeight),
          child: i <= start ? _scrim.markAction('row$i', row) : row,
        );
      },
    );
  }
}

/// The episode row (S3-KIT §2.22): 78 tall, radius 12, the ring inside; still 110 x 62; "4 · title" 14/700 with
/// the length, a quality tag and the Watched mark; the summary 13/17 on two lines. OK plays; Right, Hold OK and
/// the Menu key open the row's menu.
class _SeasonEpisodeRow extends StatelessWidget {
  const _SeasonEpisodeRow({
    super.key,
    required this.episode,
    required this.focusNode,
    required this.autofocus,
    required this.onFocused,
    required this.onPressed,
    required this.onMenu,
    required this.onUp,
    required this.onDown,
  });

  final MediaItem episode;
  final FocusNode focusNode;
  final bool autofocus;
  final VoidCallback onFocused;
  final VoidCallback onPressed;
  final VoidCallback onMenu;
  final VoidCallback onUp;
  final VoidCallback onDown;

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    final down = event is KeyDownEvent || event is KeyRepeatEvent;
    if (key == LogicalKeyboardKey.arrowUp) {
      if (down) onUp();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowDown) {
      if (down) onDown();
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.arrowRight) {
      if (event is KeyDownEvent) onMenu();
      return KeyEventResult.handled;
    }
    // No rail on this page: Left does nothing.
    if (key == LogicalKeyboardKey.arrowLeft) return KeyEventResult.handled;
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final e = episode;
    final name = NgSeasonStrings.episodeName(e.index, e.title ?? '');
    return NgPressable(
      focusNode: focusNode,
      autofocus: autofocus,
      onPressed: onPressed,
      onLongPress: onMenu,
      onKeyEvent: _onKey,
      onFocusChange: (f) {
        if (f) onFocused();
      },
      semanticLabel: name,
      builder: (context, state) {
        final tokens = NgTokens.of(context);
        final format = NgTitleFormat.of(e);
        final res = format.resolution == null ? null : ngQuietResolutionWord(format.resolution!);
        final progress = e.isWatched ? null : NgCaptions.progress(e);
        final minutes = e.durationMs == null ? null : NgSeasonStrings.minutes((e.durationMs! / 60000).round());
        final Color? fill = state.pressed
            ? Color.alphaBlend(NgKit.pressedTint, tokens.restFill)
            : state.focused
            ? Color.alphaBlend(tokens.focus.fill, tokens.restFill)
            : null;
        return NgBox(
          height: NgSeasonLayout.rowHeight,
          decoration: ShapeDecoration(
            color: fill,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: state.ringed ? BorderSide(color: tokens.accent, width: 2.5) : BorderSide.none,
            ),
            shadows: state.focused && !state.pressed ? NgKit.lift : const [],
          ),
          child: Stack(
            children: [
              Positioned(
                left: 8,
                top: 8,
                width: NgSeasonLayout.still.width,
                height: NgSeasonLayout.still.height,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ngSpoilerBlur(
                        e,
                        NgArt(
                          path: e.thumbPath ?? e.artPath,
                          serverId: e.serverId,
                          width: NgSeasonLayout.still.width,
                          height: NgSeasonLayout.still.height,
                          type: ImageType.thumb,
                        ),
                      ),
                      if (progress != null)
                        Positioned(left: 6, right: 6, bottom: 5, child: NgBar(fraction: progress, height: 3)),
                    ],
                  ),
                ),
              ),
              Positioned(
                left: NgSeasonLayout.textLeft,
                top: 10,
                right: 12,
                child: Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: NgKit.text(14, 18, tokens.textPrimary, weight: FontWeight.w700),
                      ),
                    ),
                    if (minutes != null) ...[
                      const SizedBox(width: 10),
                      Text(
                        minutes,
                        maxLines: 1,
                        softWrap: false,
                        style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w500, tabular: true),
                      ),
                    ],
                    if (res != null) ...[const SizedBox(width: 8), NgTag(res)],
                    if (e.isWatched) ...[
                      const SizedBox(width: 12),
                      NgGlyph('check', size: 12, color: tokens.watched),
                      const SizedBox(width: 4),
                      Text(
                        NgSeasonStrings.watched,
                        maxLines: 1,
                        softWrap: false,
                        style: NgKit.text(13, 18, tokens.watched, weight: FontWeight.w500),
                      ),
                    ],
                  ],
                ),
              ),
              if ((e.summary ?? '').isNotEmpty && !ngHideSpoiler(e))
                Positioned(
                  left: NgSeasonLayout.textLeft,
                  top: 31,
                  right: 12,
                  child: NgFitLines(e.summary!, maxLines: 2, style: NgKit.text(13, 17, tokens.textBody)),
                ),
            ],
          ),
        );
      },
    );
  }
}

/// The bottom fade of the list: [color] from clear at the top to solid at the bottom, dithered per device pixel
/// so the ramp never bands on the TV.
class _DitherFade extends StatelessWidget {
  const _DitherFade({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: CustomPaint(
      painter: _DitherFadePainter(color: color, pixelRatio: MediaQuery.devicePixelRatioOf(context)),
    ),
  );
}

class _DitherFadePainter extends CustomPainter {
  _DitherFadePainter({required this.color, required this.pixelRatio});

  final Color color;
  final double pixelRatio;

  static const int _tileWidth = 64;
  static final Map<(Color, int), ui.Image> _tiles = {};

  static double _fract(double v) => v - v.floorToDouble();

  /// A [_tileWidth] x [rows] strip of the ramp, one alpha level per pixel after ordered noise; made once.
  static ui.Image _tile(Color color, int rows) => _tiles.putIfAbsent((color, rows), () {
    final levels = <int, List<Offset>>{};
    for (var y = 0; y < rows; y++) {
      // Solid by 60 % of the way down, so the key hints at the bottom sit on a clean surface.
      final f = math.min(1.0, (y + .5) / rows / .6);
      final ramp = f * f * (3 - 2 * f) * 255;
      for (var x = 0; x < _tileWidth; x++) {
        final noise = _fract(52.9829189 * _fract(0.06711056 * x + 0.00583715 * y));
        final alpha = (ramp + noise).floor().clamp(0, 255);
        if (alpha > 0) (levels[alpha] ??= []).add(Offset(x + .5, y + .5));
      }
    }
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    levels.forEach((alpha, points) {
      canvas.drawPoints(
        ui.PointMode.points,
        points,
        Paint()
          ..color = color.withAlpha(alpha)
          ..strokeWidth = 1
          ..isAntiAlias = false
          ..blendMode = BlendMode.src,
      );
    });
    final picture = recorder.endRecording();
    final image = picture.toImageSync(_tileWidth, rows);
    picture.dispose();
    return image;
  });

  @override
  void paint(Canvas canvas, Size size) {
    final rows = (size.height * pixelRatio).round();
    if (rows <= 0 || size.width <= 0) return;
    final scale = 1 / pixelRatio;
    final matrix = Float64List.fromList([scale, 0, 0, 0, 0, scale, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]);
    canvas.drawRect(
      Offset.zero & size,
      Paint()
        ..shader = ui.ImageShader(
          _tile(color, rows),
          TileMode.repeated,
          TileMode.clamp,
          matrix,
          filterQuality: FilterQuality.none,
        ),
    );
  }

  @override
  bool shouldRepaint(_DitherFadePainter old) => old.color != color || old.pixelRatio != pixelRatio;
}
