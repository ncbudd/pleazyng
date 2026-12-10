import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/widgets.dart';

import '../../../utils/media_image_helper.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../onboarding/ng_onb_page.dart';
import '../parts/ng_art.dart';
import '../theme/ng_tokens.dart';
import '../widgets/ng_frost.dart';
import 'ng_detail_parts.dart';
import 'ng_movie_page.dart';

/// English strings of the detail loading and "title gone" states (to be moved to i18n).
abstract final class NgDetailStateStrings {
  static String loading(String? serverName) =>
      serverName == null || serverName.isEmpty ? 'Getting the details' : 'Getting the details from $serverName';
  static String get cast => 'Cast & crew';
  static String goneTitle(String? serverName) => serverName == null || serverName.isEmpty
      ? 'This isn’t on your server any more'
      : 'This isn’t on $serverName any more';
  static String get goneBody =>
      'It may have been removed or moved since this row was loaded. Going back refreshes the row.';
  static String get goBack => 'Go back';
  static String get lookFor => 'Look for it';
  static String get request => 'Request it';
}

/// Board positions of st-11 and st-12 (960 x 540 dp) from the left and top. The title, year, tiles, pills and
/// cast places are the movie page's ([NgMovieLayout]).
abstract final class NgDetailStateLayout {
  static const List<({double top, double width})> lines = [
    (top: 148, width: 440),
    (top: 168, width: 460),
    (top: 188, width: 300),
  ];
  static const double statusTop = 214;
  static const List<double> pillWidths = [96, 110, 130];
  static const double nameBarTop = 456;
  static const double nameBarWidth = 70;

  static const double blockTop = 140;
  static const double blockTitleTop = 202;
  static const double blockBodyTop = 234;
  static const double blockPillsTop = 292;
  static const double blockWidth = 420;
}

/// The blurred backdrop of the detail states and the season page: the art at [path] through the pre-blur cache
/// under one flat dim (no gradient). Until the blur is there, and when there is no art, the flat page colour of
/// the parent shows.
class NgDetailFrost extends StatefulWidget {
  const NgDetailFrost({super.key, required this.path, this.serverId});

  final String? path;
  final String? serverId;

  @override
  State<NgDetailFrost> createState() => _NgDetailFrostState();
}

class _NgDetailFrostState extends State<NgDetailFrost> {
  ui.Image? _image;
  String? _key;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _resolve();
  }

  @override
  void didUpdateWidget(NgDetailFrost old) {
    super.didUpdateWidget(old);
    if (old.path != widget.path || old.serverId != widget.serverId) _resolve();
  }

  void _resolve() {
    final path = widget.path;
    final key = path == null || path.isEmpty ? null : 'frost:${widget.serverId}:$path';
    if (key == _key) return;
    _key = key;
    _image = null;
    if (key == null) return;
    final provider = ngArtProvider(
      context,
      path: path!,
      serverId: widget.serverId,
      width: 320,
      height: 180,
      type: ImageType.thumb,
    );
    if (provider == null) return;
    unawaited(_load(key, provider));
  }

  Future<void> _load(String key, ImageProvider provider) async {
    ui.Image? image;
    try {
      image = await NgPreBlurCache.instance.get(key, provider, NgBlurRecipe.frost);
    } catch (_) {
      // best-effort: without the blur the flat page colour stays.
      image = null;
    }
    if (mounted && _key == key) setState(() => _image = image);
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image == null) return const SizedBox.expand();
    return Stack(
      fit: StackFit.expand,
      children: [
        RawImage(image: image, fit: BoxFit.cover),
        const ColoredBox(color: NgKit.panelDim),
      ],
    );
  }
}

/// The title 46/48 ending at y 104, as on the movie page.
class _StateTitle extends StatelessWidget {
  const _StateTitle(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final style = NgKit.text(46, 48, tokens.textPrimary, weight: FontWeight.w700).copyWith(
      letterSpacing: -0.46,
      shadows: const [Shadow(color: Color(0x66000000), blurRadius: 10, offset: Offset(0, 2))],
    );
    return Text(
      ngTitleLines(title, style, NgMovieLayout.titleWidth),
      maxLines: 2,
      overflow: TextOverflow.ellipsis,
      style: style,
    );
  }
}

/// st-11: a detail page while nothing but the card is known. The title and year show at once; the rest are quiet
/// flat shapes at the movie page's places. Nothing is focusable; Back works through the route.
class NgDetailLoading extends StatefulWidget {
  const NgDetailLoading({
    super.key,
    required this.title,
    this.year,
    this.posterPath,
    this.serverId,
    this.serverName,
  });

  final String title;
  final int? year;
  final String? posterPath;

  /// The server [posterPath] belongs to (art is resolved per server, as on the other detail pages).
  final String? serverId;
  final String? serverName;

  @override
  State<NgDetailLoading> createState() => _NgDetailLoadingState();
}

class _NgDetailLoadingState extends State<NgDetailLoading> with SingleTickerProviderStateMixin {
  /// One spinner turn takes 900 ms; the shapes breathe once per 1.8 s.
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1800),
  );

  @override
  void initState() {
    super.initState();
    if (!NgKit.debugFreezeMotion) _motion.repeat();
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final reduce = MediaQuery.disableAnimationsOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final people =
            math.max(
              0,
              ((size.width - NgMovieLayout.left - NgMovieLayout.right - NgPersonTile.textWidth) / NgPersonTile.pitch)
                  .floor(),
            ) +
            1;
        return ColoredBox(
          color: tokens.base,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned.fill(
                child: NgDetailFrost(path: widget.posterPath, serverId: widget.serverId),
              ),
              Positioned(
                left: NgMovieLayout.left,
                top: 0,
                height: NgMovieLayout.logoBottom,
                width: math.min(NgMovieLayout.titleWidth, size.width - 2 * NgMovieLayout.left),
                child: Align(alignment: Alignment.bottomLeft, child: _StateTitle(widget.title)),
              ),
              if (widget.year != null)
                Positioned(
                  left: NgMovieLayout.left,
                  top: NgMovieLayout.metaTop,
                  child: NgFactsLine(['${widget.year}']),
                ),
              Positioned(
                left: NgMovieLayout.left,
                top: NgMovieLayout.castTitleTop,
                child: NgRowTitle(NgDetailStateStrings.cast),
              ),
              Positioned.fill(
                child: AnimatedBuilder(
                  animation: _motion,
                  builder: (context, _) {
                    final wave = 0.5 - 0.5 * math.cos(2 * math.pi * _motion.value);
                    final bone = const Color(0xFFF6EFE7).withValues(alpha: .08 * (1 - .4 * wave));
                    return Stack(
                      children: [
                        ..._bones(bone, people),
                        Positioned(
                          left: NgMovieLayout.left,
                          top: NgDetailStateLayout.statusTop,
                          height: 16,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              SizedBox.square(
                                dimension: 14,
                                child: CustomPaint(
                                  painter: NgArcPainter(
                                    color: tokens.accent,
                                    turn: reduce ? 0 : (_motion.value * 2) % 1,
                                    stroke: 2.5,
                                    opacity: reduce ? 1 - .5 * wave : 1,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 7),
                              Text(
                                NgDetailStateStrings.loading(widget.serverName),
                                maxLines: 1,
                                softWrap: false,
                                style: NgKit.text(13, 16, tokens.textSecondary, weight: FontWeight.w500),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const Positioned(right: NgMovieLayout.right, top: 27, child: NgClock()),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _bones(Color color, int people) {
    Widget bone(double left, double top, double width, double height, double radius) => Positioned(
      left: left,
      top: top,
      width: width,
      height: height,
      child: DecoratedBox(
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(radius)),
      ),
    );
    var pillLeft = NgMovieLayout.controlLeft;
    final pills = <Widget>[];
    for (final w in NgDetailStateLayout.pillWidths) {
      pills.add(bone(pillLeft, NgMovieLayout.pillsTop, w, 36, 18));
      pillLeft += w + ngDetailPillGap;
    }
    return [
      for (final l in NgDetailStateLayout.lines) bone(NgMovieLayout.left, l.top, l.width, 10, 5),
      bone(NgMovieLayout.controlLeft, NgMovieLayout.tilesTop, 184, 56, 16),
      bone(NgMovieLayout.controlLeft + 184 + NgMovieLayout.tileGap, NgMovieLayout.tilesTop, 184, 56, 16),
      ...pills,
      for (var i = 0; i < people; i++) ...[
        bone(
          NgMovieLayout.left + i * NgPersonTile.pitch,
          NgMovieLayout.castTop,
          NgPersonTile.photo,
          NgPersonTile.photo,
          NgPersonTile.photo / 2,
        ),
        bone(
          NgMovieLayout.left + i * NgPersonTile.pitch,
          NgDetailStateLayout.nameBarTop,
          NgDetailStateLayout.nameBarWidth,
          10,
          5,
        ),
      ],
    ];
  }
}

/// st-12: the title is no longer on the server. The state block (S3-KIT §2.14) at (48,140) with the coral alert
/// icon; Go back is first and focused; a pill whose callback is null is not drawn. [year] is kept from the card
/// but the board draws the title only.
class NgDetailGone extends StatelessWidget {
  const NgDetailGone({
    super.key,
    required this.title,
    this.year,
    this.posterPath,
    this.serverId,
    required this.onBack,
    this.onLookFor,
    this.onRequest,
    this.serverName,
  });

  final String title;
  final int? year;
  final String? posterPath;

  /// The server [posterPath] belongs to.
  final String? serverId;
  final VoidCallback onBack;
  final VoidCallback? onLookFor;
  final VoidCallback? onRequest;
  final String? serverName;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        final width = math.min(NgDetailStateLayout.blockWidth, size.width - 2 * NgMovieLayout.left);
        return ColoredBox(
          color: tokens.base,
          child: Stack(
            clipBehavior: Clip.hardEdge,
            children: [
              Positioned.fill(
                child: NgDetailFrost(path: posterPath, serverId: serverId),
              ),
              Positioned(
                left: NgMovieLayout.left,
                top: 0,
                height: NgMovieLayout.logoBottom,
                width: math.min(NgMovieLayout.titleWidth, size.width - 2 * NgMovieLayout.left),
                child: Align(alignment: Alignment.bottomLeft, child: _StateTitle(title)),
              ),
              Positioned(
                left: NgMovieLayout.left,
                top: NgDetailStateLayout.blockTop,
                width: 48,
                height: 48,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: tokens.restFill,
                    shape: CircleBorder(side: BorderSide(color: tokens.innerLine)),
                  ),
                  child: const Center(child: NgGlyph('alert', size: 24, color: NgKit.error)),
                ),
              ),
              Positioned(
                left: NgMovieLayout.left,
                top: NgDetailStateLayout.blockTitleTop,
                right: NgMovieLayout.right,
                child: Text(
                  NgDetailStateStrings.goneTitle(serverName),
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: NgKit.text(20, 26, tokens.textPrimary, weight: FontWeight.w700),
                ),
              ),
              Positioned(
                left: NgMovieLayout.left,
                top: NgDetailStateLayout.blockBodyTop,
                width: width,
                child: Text(
                  NgDetailStateStrings.goneBody,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: NgKit.text(14, 20, tokens.textBody),
                ),
              ),
              Positioned(
                left: NgMovieLayout.left,
                top: NgDetailStateLayout.blockPillsTop,
                child: NgPillRow(
                  children: [
                    NgPill(label: NgDetailStateStrings.goBack, icon: 'left', autofocus: true, onPressed: onBack),
                    if (onLookFor != null) NgPill(label: NgDetailStateStrings.lookFor, onPressed: onLookFor),
                    if (onRequest != null) NgPill(label: NgDetailStateStrings.request, onPressed: onRequest),
                  ],
                ),
              ),
              const Positioned(right: NgMovieLayout.right, top: 27, child: NgClock()),
            ],
          ),
        );
      },
    );
  }
}
