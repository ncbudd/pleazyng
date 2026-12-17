import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../utils/media_navigation_helper.dart';

/// An explicit details action embedded in a card or spotlight caption.
class NgDetailLink extends StatelessWidget {
  const NgDetailLink({super.key, required this.item, required this.target, required this.child});

  final MediaItem item;
  final MediaDetailLinkTarget target;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final destination = mediaDetailLinkItemFor(item, target);
    if (destination == null) return child;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      child: Semantics(
        link: true,
        label: target == MediaDetailLinkTarget.title ? destination.displayTitle : null,
        excludeSemantics: target == MediaDetailLinkTarget.title,
        child: GestureDetector(onTap: () => unawaited(navigateToMediaDetailLink(context, destination)), child: child),
      ),
    );
  }
}

/// Gives the season and episode their own hit targets in an episode's meta line.
class NgEpisodeDetailLine extends StatelessWidget {
  const NgEpisodeDetailLine({super.key, required this.item, required this.meta, required this.style});

  final MediaItem item;
  final String meta;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    final season = item.parentIndex;
    final episode = item.index;
    final text = Text(meta, maxLines: 1, overflow: TextOverflow.ellipsis, style: style);
    if (item.kind != MediaKind.episode) return text;
    if (season == null || episode == null) {
      return NgDetailLink(item: item, target: MediaDetailLinkTarget.episode, child: text);
    }
    final prefix = t.ng.seasonEpisode(season: season, episode: episode);
    if (!meta.startsWith(prefix)) return text;
    final seasonLabel = t.common.seasonNumber(number: season);
    final episodeLabel = t.ng.s3c.detail.episodeShort(e: episode);
    final rest = meta.substring(prefix.length);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        NgDetailLink(
          item: item,
          target: MediaDetailLinkTarget.season,
          child: Text(seasonLabel, maxLines: 1, style: style),
        ),
        Flexible(
          child: NgDetailLink(
            item: item,
            target: MediaDetailLinkTarget.episode,
            child: Text(' $episodeLabel$rest', maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
          ),
        ),
      ],
    );
  }
}
