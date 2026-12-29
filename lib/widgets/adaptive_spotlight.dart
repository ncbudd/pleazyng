import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../i18n/presentation_formats.dart';
import '../i18n/strings.g.dart';
import '../media/media_item.dart';
import '../media/media_item_types.dart';
import '../media/media_server_client.dart';
import '../providers/watch_state_store.dart';
import '../utils/content_utils.dart';
import '../utils/formatters.dart';
import '../utils/layout_constants.dart';
import '../utils/tone_mapped_logo_image.dart';
import 'app_icon.dart';
import 'fitting_title_text.dart';
import 'optimized_media_image.dart';
import 'watched_indicator.dart';

/// Ng's spotlight composition in native logical pixels. Both the stock home
/// carousel and user-configured hero rows retain their own paging and gestures.
class AdaptiveSpotlight extends StatelessWidget {
  const AdaptiveSpotlight({
    super.key,
    required this.item,
    required this.client,
    required this.hideSpoilers,
    required this.onDetails,
    required this.onPlay,
  });

  final MediaItem item;
  final MediaServerClient? client;
  final bool hideSpoilers;
  final VoidCallback onDetails;
  final ValueChanged<MediaItem> onPlay;

  static double heightOf(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final short = size.height < 500;
    final phone = ScreenBreakpoints.isMobile(size.width);
    final preferred = short ? size.height * .88 : size.height * (phone ? .58 : .54);
    final text = MediaQuery.textScalerOf(context).scale(14);
    return MediaQuery.paddingOf(context).top +
        math.max(preferred.clamp(0.0, phone ? 510.0 : 680.0), (short ? 244.0 : 290.0) + 3 * text);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ink = theme.colorScheme.onSurface;
    final base = theme.scaffoldBackgroundColor;
    final media = context.withFreshWatchState(item);
    final hidden = hideSpoilers && media.shouldHideSpoiler;
    final title = media.isEpisode ? media.grandparentTitle ?? media.displayTitle : media.displayTitle;
    final facts = [
      if (media.isMovie) t.discover.movie else if (media.isEpisode || media.isShow) t.discover.tvShow,
      if (media.year != null) media.year.toString(),
      if (media.rating != null) '★ ${formatRating(media.rating!)}',
      if (media.contentRating != null) formatContentRating(media.contentRating!),
    ].join('   ');
    final episode = media.isEpisode && media.parentIndex != null && media.index != null
        ? 'S${media.parentIndex} E${media.index}'
        : null;
    final summary = hidden ? null : media.summary?.trim();
    final progress = media.hasActiveProgress ? media.viewOffsetMs! / media.durationMs! : null;
    final play = progress == null
        ? t.common.play
        : t.discover.minutesLeft(
            minutes: formatDecimal(((media.durationMs! - media.viewOffsetMs!) / 60000).ceil(), maximumDecimals: 0),
          );

    return SafeArea(
      top: false,
      bottom: false,
      child: LayoutBuilder(
        builder: (context, box) {
          final compact = ScreenBreakpoints.isMobile(box.maxWidth);
          final wide = ScreenBreakpoints.isWideTabletOrLarger(box.maxWidth);
          final gutter = compact
              ? 16.0
              : wide
              ? 48.0
              : 32.0;
          final width = compact ? box.maxWidth : math.min(660.0, box.maxWidth * (wide ? .56 : .73));
          final alignment = compact ? Alignment.bottomCenter : AlignmentDirectional.bottomStart;
          final align = compact ? TextAlign.center : TextAlign.start;
          final scale = MediaQuery.textScalerOf(context).scale(14);
          final showSummary = box.maxHeight > 335 + 5 * scale && summary != null && summary.isNotEmpty;
          final logoWidth = math.min(width - 2 * gutter, wide ? 380.0 : 290.0).clamp(0.0, 380.0);
          return Stack(
            fit: StackFit.expand,
            children: [
              IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: compact ? Alignment.bottomCenter : AlignmentDirectional.centerStart,
                      end: compact ? Alignment.topCenter : AlignmentDirectional.centerEnd,
                      colors: [base, base.withValues(alpha: .79), base.withValues(alpha: 0)],
                      stops: compact ? const [0, .32, .8] : const [0, .29, .84],
                    ),
                  ),
                ),
              ),
              Align(
                alignment: alignment,
                child: SizedBox(
                  width: width,
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(gutter, MediaQuery.paddingOf(context).top + 56, gutter, 48),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.end,
                      crossAxisAlignment: compact ? CrossAxisAlignment.center : CrossAxisAlignment.start,
                      children: [
                        Flexible(
                          child: LayoutBuilder(
                            builder: (context, room) => InkWell(
                              onTap: onDetails,
                              child: ClearLogoImage(
                                client: client,
                                logoPath: media.clearLogoPath,
                                width: logoWidth,
                                height: math.min(room.maxHeight, wide ? 108.0 : 84.0),
                                fallbackWidth: room.maxWidth,
                                alignment: alignment.resolve(Directionality.of(context)),
                                logoToneTarget: logoToneTargetFor(surface: base, foreground: ink),
                                fallbackBuilder: (context) => FittingTitleText(
                                  title,
                                  alignment: alignment,
                                  textAlign: align,
                                  minFontSize: 16,
                                  style: theme.textTheme.displaySmall?.copyWith(
                                    fontSize: compact
                                        ? 32
                                        : wide
                                        ? 48
                                        : 38,
                                    height: 1.06,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: -.8,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (facts.isNotEmpty || episode != null) ...[
                          const SizedBox(height: 10),
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              WatchedCheck(item: media),
                              Flexible(
                                child: Text(
                                  [?episode, if (facts.isNotEmpty) facts].join('   '),
                                  textAlign: align,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelLarge?.copyWith(color: ink, fontWeight: FontWeight.w600),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (showSummary) ...[
                          const SizedBox(height: 8),
                          Text(
                            summary,
                            textAlign: align,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(color: ink.withValues(alpha: .9), height: 1.35),
                          ),
                        ],
                        const SizedBox(height: 14),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (final primary in [true, false]) ...[
                              if (!primary) const SizedBox(width: 10),
                              Flexible(
                                child: FilledButton(
                                  style: FilledButton.styleFrom(
                                    minimumSize: const Size(48, 48),
                                    padding: EdgeInsets.symmetric(horizontal: compact ? 12 : 18, vertical: 8),
                                    backgroundColor: primary ? ink : Color.alphaBlend(ink.withValues(alpha: .10), base),
                                    foregroundColor: primary ? base : ink,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(8),
                                      side: primary ? BorderSide.none : BorderSide(color: ink.withValues(alpha: .18)),
                                    ),
                                  ),
                                  onPressed: primary ? () => onPlay(media) : onDetails,
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      AppIcon(
                                        primary ? Symbols.play_arrow_rounded : Symbols.info_rounded,
                                        size: 20,
                                        fill: primary ? 1 : 0,
                                      ),
                                      if (primary || (width >= 300 && scale <= 22)) ...[
                                        const SizedBox(width: 6),
                                        Flexible(
                                          child: Column(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Text(
                                                primary ? play : t.discover.findNext.details,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                              ),
                                              if (primary && progress != null) ...[
                                                const SizedBox(height: 4),
                                                SizedBox(
                                                  width: 72,
                                                  child: LinearProgressIndicator(
                                                    value: progress,
                                                    minHeight: 3,
                                                    backgroundColor: base.withValues(alpha: .25),
                                                    color: base,
                                                  ),
                                                ),
                                              ],
                                            ],
                                          ),
                                        ),
                                      ] else
                                        Semantics(label: t.discover.findNext.details),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
