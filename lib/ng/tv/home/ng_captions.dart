import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../utils/formatters.dart';
import '../../core/media/ng_format.dart';

/// Caption text for Home cards (TV-SPEC §3 card sizes and §5).
abstract final class NgCaptions {
  static const String separator = ' · ';

  /// Line two of a focused poster: "2014 · 4K · 3D".
  static String posterMeta(MediaItem item) {
    final format = NgTitleFormat.of(item);
    return [
      if (item.year != null) '${item.year}',
      if (format.resolution != null) ngResolutionWord(format.resolution!),
      if (format.any3D) ngThreeDWord,
    ].join(separator);
  }

  /// The always-on quality line under a poster (S1 5.8, behind [NgTokens.posterQualityLine]): "1080p is
  /// silent, everything else is named": "4K", "4K · 3D", "3D", "720p", "SD"; empty for plain 1080p.
  static String posterQuality(MediaItem item) {
    final format = NgTitleFormat.of(item);
    final resolution = format.resolution;
    return [
      if (resolution != null && resolution != NgResolution.fullHd) ngResolutionWord(resolution),
      if (format.any3D) ngThreeDWord,
    ].join(separator);
  }

  /// Line one of a landscape card: the show for an episode, else the title.
  static String landscapeTitle(MediaItem item) => item.displayTitle;

  /// Line two of a landscape card: "S2 E4 · Next episode", "S1 E5 · 9 min left", "1h 12m left · 4K".
  static String landscapeMeta(MediaItem item) {
    final parts = <String>[];
    if (item.kind == MediaKind.episode && item.parentIndex != null && item.index != null) {
      parts.add(t.ng.seasonEpisode(season: item.parentIndex!, episode: item.index!));
    }
    final remaining = remainingMs(item);
    if (remaining != null) {
      parts.add(t.ng.timeLeft(time: formatDurationTextual(remaining)));
    } else if (item.kind == MediaKind.episode) {
      parts.add(t.ng.nextEpisode);
    }
    if (item.kind != MediaKind.episode) {
      final format = NgTitleFormat.of(item);
      if (format.resolution != null) parts.add(ngResolutionWord(format.resolution!));
    }
    return parts.join(separator);
  }

  /// Milliseconds left of an item in progress, rounded to the minute; null when not started.
  static int? remainingMs(MediaItem item) {
    if (!item.hasActiveProgress) return null;
    final left = item.durationMs! - item.viewOffsetMs!;
    return left < 60000 ? 60000 : left;
  }

  /// Watched fraction of an item in progress, else null.
  static double? progress(MediaItem item) {
    if (!item.hasActiveProgress) return null;
    return item.viewOffsetMs! / item.durationMs!;
  }

  /// The hero meta line before the tags: "2010 · PG · 1h 38m · Animation".
  static String heroMeta(MediaItem item) => [
    if (item.year != null) '${item.year}',
    if (item.contentRating != null && item.contentRating!.isNotEmpty) item.contentRating!,
    if (item.durationMs != null && item.durationMs! > 0 && item.kind == MediaKind.movie)
      formatDurationTextual(item.durationMs!),
    if (item.genres != null && item.genres!.isNotEmpty) item.genres!.first,
  ].join(separator);
}
