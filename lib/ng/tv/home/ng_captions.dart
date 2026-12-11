import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../core/media/ng_format.dart';
import '../../core/media/ng_duration.dart';

/// Caption text for Home cards (TV-SPEC §3 card sizes and §5).
abstract final class NgCaptions {
  static const String separator = ' · ';

  /// The quality line of a poster from its formats ([NgTitleFormat], one item or every copy of a merged title).
  /// At rest "1080p is silent, everything else is named" ("4K", "4K · 3D", "3D", "720p", "SD", or empty for plain
  /// 1080p); focused ([name1080p]) the line names 1080p too ("1080p · 3D").
  static String quality(NgTitleFormat format, {bool name1080p = false}) {
    final resolution = format.resolution;
    return [
      if (resolution != null && (name1080p || resolution != NgResolution.fullHd)) ngResolutionWord(resolution),
      if (format.any3D) ngThreeDWord,
    ].join(separator);
  }

  /// The badges on a poster (S2 "Poster badges"), top to bottom: (b) one per special copy, resolution above 3D
  /// ("4K", "3D"); [bestOnly] (a) just the best copy, or "3D" when 3D is the only special copy. 1080p is silent.
  static List<String> badges(NgTitleFormat format, {bool bestOnly = false}) {
    final resolution = format.resolution;
    final named = resolution != null && resolution != NgResolution.fullHd;
    final all = [if (named) ngResolutionWord(resolution), if (format.any3D) ngThreeDWord];
    return bestOnly ? all.take(1).toList() : all;
  }

  /// The resting quality line under a poster (S2 card captions, behind [NgTokens.posterQualityLine]).
  static String posterQuality(MediaItem item) => quality(NgTitleFormat.of(item));

  /// Line one of a focused poster: the quality; 1080p stays silent here too (R3 ruling).
  static String focusedQuality(MediaItem item) => quality(NgTitleFormat.of(item));

  /// The year shown after a focused poster's title, or null.
  static String? year(MediaItem item) => item.year == null ? null : '${item.year}';

  /// Line one of a landscape card: the show for an episode, else the title.
  static String landscapeTitle(MediaItem item) => item.displayTitle;

  /// Line two of a landscape card, ending in the quality (S2): "S2 E4 · Next episode · 4K", "9 min left · 1080p".
  static String landscapeMeta(MediaItem item) {
    final parts = <String>[];
    if (item.kind == MediaKind.episode && item.parentIndex != null && item.index != null) {
      parts.add(t.ng.seasonEpisode(season: item.parentIndex!, episode: item.index!));
    }
    final remaining = remainingMs(item);
    if (remaining != null) {
      parts.add(t.ng.timeLeft(time: ngRuntime(remaining)));
    } else if (item.kind == MediaKind.episode) {
      parts.add(t.ng.nextEpisode);
    } else {
      // A filler card (a title, not something in progress) still gets its second line: why it is here (R6 H2).
      final added = item.addedAt;
      final recent =
          added != null && DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(added * 1000)).inDays <= 45;
      if (recent) parts.add(t.ng.heroJustAdded);
      if (item.year != null) parts.add('${item.year}');
      final genres = item.genres;
      if (!recent && genres != null && genres.isNotEmpty) parts.add(genres.first);
    }
    final format = NgTitleFormat.of(item);
    final resolution = format.resolution;
    if (resolution != null && resolution != NgResolution.fullHd) parts.add(ngResolutionWord(resolution));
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
    if (item.kind == MediaKind.episode && item.parentIndex != null && item.index != null)
      t.ng.seasonEpisode(season: item.parentIndex!, episode: item.index!),
    if (item.kind == MediaKind.episode && (item.title ?? '').isNotEmpty) item.title!,
    if (item.year != null) '${item.year}',
    if (item.contentRating != null && item.contentRating!.isNotEmpty) item.contentRating!,
    if (item.durationMs != null && item.durationMs! > 0 && item.kind == MediaKind.movie) ngRuntime(item.durationMs!),
    if (item.durationMs != null && item.durationMs! > 0 && item.kind == MediaKind.episode) ngRuntime(item.durationMs!),
    if (item.kind != MediaKind.episode && item.genres != null && item.genres!.isNotEmpty) item.genres!.first,
  ].join(separator);
}
