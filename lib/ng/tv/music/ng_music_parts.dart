import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../../media/media_item.dart';
import '../../../utils/media_image_helper.dart';
import '../../../widgets/watched_indicator.dart';
import '../../core/music/ng_music_model.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_pressable.dart';
import '../parts/ng_art.dart';
import '../theme/ng_obsidian.dart';
import '../theme/ng_tokens.dart';
import '../widgets/ng_surfaces.dart';
import '../kit/ng_look_ahead.dart';

/// Board sizes of the Music pages (S3 mus-01 .. mus-05, 960 x 540 dp, which the TV canvas lays out at the same dp).
abstract final class NgMusicLayout {
  /// A square cover card of a home row: 124 dp, 12 apart (mus-01).
  static const double card = 124;
  static const double cardGap = 12;
  static const double pitch = card + cardGap;

  /// Under the cover: the title line and the one under it, 6 down.
  static const double captionHeight = 38;
  static const double titleHeight = 20;
  static const double titleGap = 6;
  static const double rowGap = 10;

  /// Title, cards, captions and the gap to the next row: the pitch of the board's two rows (204 dp).
  static const double rowPitch = titleHeight + titleGap + card + captionHeight + rowGap;

  /// A cover on the album and artist pages.
  static const double radius = 8;
}

/// A cover picture: the server's cover, or a quiet glyph on the placeholder when a card has none.
class NgMusicCover extends StatelessWidget {
  const NgMusicCover({
    super.key,
    required this.path,
    required this.serverId,
    required this.size,
    this.round = false,
    this.glyph = 'music',
    this.artwork,
  });

  final String? path;
  final String? serverId;
  final double size;
  final bool round;
  final String glyph;

  /// Replaces the server picture (tests).
  final Widget? artwork;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    Widget art;
    if (artwork != null) {
      art = SizedBox.square(dimension: size, child: artwork);
    } else if ((path ?? '').isEmpty) {
      art = SizedBox.square(
        dimension: size,
        child: ColoredBox(
          color: tokens.placeholder,
          child: Center(
            child: NgGlyph(glyph, size: size / 4, color: tokens.textTertiary),
          ),
        ),
      );
    } else {
      art = NgArt(path: path, serverId: serverId, width: size, height: size, type: ImageType.square, circle: round);
    }
    return round ? ClipOval(child: art) : art;
  }
}

/// One card of a Music row: a square cover in the card frame, the title and a line under it. OK opens or plays;
/// Hold OK (and the Menu key) open [onMenu] when there is one.
class NgMusicCardView extends StatelessWidget {
  const NgMusicCardView({
    super.key,
    required this.card,
    required this.focusNode,
    required this.onPressed,
    this.onMenu,
    this.onFocused,
    this.size = NgMusicLayout.card,
    this.autofocus = false,
    this.artwork,
    this.captions = true,
  });

  final NgMusicCard card;
  final FocusNode focusNode;
  final VoidCallback onPressed;
  final VoidCallback? onMenu;
  final VoidCallback? onFocused;
  final double size;
  final bool autofocus;
  final Widget? artwork;
  final bool captions;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final round = card.kind == NgMusicCardKind.artist;
    final glyph = switch (card.kind) {
      NgMusicCardKind.station || NgMusicCardKind.radio => 'radio',
      NgMusicCardKind.recipe => 'compass',
      NgMusicCardKind.playlist => 'list',
      NgMusicCardKind.artist => 'person',
      _ => 'music',
    };
    final dimmed = NgDimRow.of(context);
    return NgPressable(
      focusNode: focusNode,
      autofocus: autofocus,
      onPressed: onPressed,
      onLongPress: onMenu,
      onFocusChange: (focused) {
        if (focused) onFocused?.call();
      },
      semanticLabel: card.subtitle == null ? card.title : '${card.title}, ${card.subtitle}',
      builder: (context, state) => SizedBox(
        width: size,
        height: size + (captions ? NgMusicLayout.captionHeight : 0),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            NgCardFrame(
              size: Size.square(size),
              radius: round ? size / 2 : NgMusicLayout.radius,
              focused: state.ringed,
              dimmed: dimmed && !state.ringed,
              child: WatchedArtwork(
                item: round ? null : card.item,
                child: NgMusicCover(
                  path: card.artPath,
                  serverId: card.serverId,
                  size: size,
                  round: round,
                  glyph: glyph,
                  artwork: artwork,
                ),
              ),
            ),
            if (captions)
              Positioned(
                left: 0,
                top: size + 6,
                width: size,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      card.title,
                      maxLines: 1,
                      softWrap: false,
                      overflow: TextOverflow.ellipsis,
                      style: tokens.captionTitle(tokens.textPrimary),
                    ),
                    if ((card.subtitle ?? '').isNotEmpty)
                      Text(
                        card.subtitle!,
                        maxLines: 1,
                        softWrap: false,
                        overflow: TextOverflow.ellipsis,
                        style: tokens.caption,
                      ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// What a card may do besides OK: its menu (Hold OK) and a stand-in cover for tests. The app version wraps the
/// card in Keith's item menu; Hold OK then opens it in the NG More panel.
abstract class NgMusicCardActions {
  const NgMusicCardActions();

  /// Wraps [child] (a card) so [showMenu] can find the item menu above it.
  Widget decorate(BuildContext context, NgMusicCard card, Widget child) => child;

  bool hasMenu(NgMusicCard card) => false;

  /// Opens the menu of the card whose focus context is [focusContext].
  void showMenu(BuildContext focusContext, NgMusicCard card) {}

  /// A picture to draw instead of the server's cover (tests), or null.
  Widget? artworkFor(NgMusicCard card) => null;
}

/// A horizontal row of cards with its title. Every card is built so the D-pad can reach the ones past the edge;
/// the row slides so the focused card (and its ring) stays inside the safe line.
class NgMusicRowView extends StatefulWidget {
  const NgMusicRowView({
    super.key,
    required this.row,
    required this.nodeFor,
    required this.onPressed,
    required this.actions,
    this.firstAutofocus = false,
    this.onFocused,
    this.safeRight = 60,
  });

  final NgMusicRow row;
  final FocusNode Function(NgMusicCard card) nodeFor;
  final void Function(BuildContext context, NgMusicCard card) onPressed;
  final NgMusicCardActions actions;
  final bool firstAutofocus;

  /// Called when any card of the row takes focus (the page scrolls the row into view).
  final VoidCallback? onFocused;

  /// How far from the right edge a focused card may come.
  final double safeRight;

  @override
  State<NgMusicRowView> createState() => NgMusicRowViewState();
}

class NgMusicRowViewState extends State<NgMusicRowView> {
  final ScrollController _scroll = ScrollController();

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _reveal(int index) {
    if (!_scroll.hasClients) return;
    final position = _scroll.position;
    final left = index * NgMusicLayout.pitch;
    final right = left + NgMusicLayout.card;
    var target = _scroll.offset;
    if (right > target + position.viewportDimension - widget.safeRight) {
      target = right - (position.viewportDimension - widget.safeRight);
    }
    if (left < target + 8) target = math.max(0, left - 8);
    target = target.clamp(0.0, position.maxScrollExtent);
    if ((target - _scroll.offset).abs() < .5) return;
    if (NgKit.debugFreezeMotion) {
      _scroll.jumpTo(target);
    } else {
      unawaited(_scroll.animateTo(target, duration: const Duration(milliseconds: 240), curve: NgKit.ease));
    }
  }

  @override
  Widget build(BuildContext context) {
    final row = widget.row;
    final tokens = NgTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: NgMusicLayout.titleHeight,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Text(
                row.title,
                maxLines: 1,
                softWrap: false,
                style: NgKit.text(16, 20, tokens.textPrimary, weight: FontWeight.w600),
              ),
              if ((row.caption ?? '').isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(row.caption!, style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500)),
              ],
            ],
          ),
        ),
        const SizedBox(height: NgMusicLayout.titleGap),
        NgDimRow(
          child: SizedBox(
            // Room for the focus ring above and below the covers; the captions sit inside.
            height: NgMusicLayout.card + NgMusicLayout.captionHeight + 12,
            child: NgLookAhead(
              child: SingleChildScrollView(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                // The first cover clears the rail (B37 lead inset).
                padding: const EdgeInsets.only(left: NgObsidian.leadInset, top: 6, bottom: 6, right: 60),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final (i, card) in row.cards.indexed)
                      Padding(
                        padding: EdgeInsets.only(right: i == row.cards.length - 1 ? 0 : NgMusicLayout.cardGap),
                        child: widget.actions.decorate(
                          context,
                          card,
                          Builder(
                            builder: (context) => NgMusicCardView(
                              key: ValueKey('${row.id}/${card.key}'),
                              card: card,
                              focusNode: widget.nodeFor(card),
                              autofocus: widget.firstAutofocus && i == 0,
                              artwork: widget.actions.artworkFor(card),
                              onPressed: () => widget.onPressed(context, card),
                              onMenu: widget.actions.hasMenu(card)
                                  ? () => widget.actions.showMenu(context, card)
                                  : null,
                              onFocused: () {
                                _reveal(i);
                                widget.onFocused?.call();
                              },
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// The blurred cover that sits behind the album and artist pages (mus-04, mus-05): the picture stretched across
/// the page, softened, with the page colour pulled over it so the text stays on a dark, calm ground.
class NgMusicBackdrop extends StatelessWidget {
  const NgMusicBackdrop({super.key, required this.item, required this.size, this.artwork, this.path});

  final MediaItem? item;
  final Size size;
  final Widget? artwork;

  /// Overrides the item's own cover path.
  final String? path;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final base = tokens.base;
    final cover = path ?? item?.thumbPath;
    return IgnorePointer(
      child: SizedBox.fromSize(
        size: size,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ColoredBox(color: base),
            if (artwork != null || (cover ?? '').isNotEmpty)
              Transform.scale(
                scale: 1.5,
                child: artwork != null
                    // A given widget cannot be pre-blurred: it keeps the live blur, in its own layer.
                    ? RepaintBoundary(
                        child: ImageFiltered(imageFilter: _blur, child: artwork),
                      )
                    : NgSoftArt(
                        path: cover,
                        serverId: item?.serverId,
                        sigma: 36,
                        displayWidth: size.width,
                        pixels: 64,
                        type: ImageType.square,
                        fetchWidth: 240,
                        fetchHeight: 240,
                      ),
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [base.withValues(alpha: .78), base.withValues(alpha: .66), base.withValues(alpha: .86)],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static final _blur = ui.ImageFilter.blur(sigmaX: 36, sigmaY: 36, tileMode: TileMode.clamp);
}
