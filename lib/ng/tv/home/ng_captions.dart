import 'package:intl/intl.dart';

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
  /// Null when the title already ends in "(YYYY)" (R11 G1: "The Body (2026) · 2026").
  static String? year(MediaItem item) {
    final year = item.year;
    if (year == null) return null;
    final title = (item.displayTitle).trimRight();
    if (title.endsWith('($year)')) return null;
    return '$year';
  }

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

  /// The hero meta line before the tags: "2010 · PG · 1h 38m · Animation". The library Recommended pages
  /// ([library]) use the Plex-style lines: episode "S22 E5 · Oct 1, 2026 · 47m · TV-14", series "2015 · 22 seasons ·
  /// TV-14", movie "2024 · 2h 14m · PG-13", each with "· 12m left" when partly watched.
  static String heroMeta(MediaItem item, {bool library = false, bool ratingInText = true}) {
    // One order on every page (Nick 12-11): year · rating · runtime · genre, then the progress ("1h 9m left") last.
    final rating = item.contentRating != null && item.contentRating!.isNotEmpty ? item.contentRating! : null;
    final runtime = item.durationMs != null && item.durationMs! > 0 ? ngRuntime(item.durationMs!) : null;
    final left = remainingMs(item);
    final leftText = left == null ? null : t.ng.timeLeft(time: ngRuntime(left));
    final genre = item.genres != null && item.genres!.isNotEmpty ? item.genres!.first : null;
    if (library) {
      switch (item.kind) {
        case MediaKind.episode:
          final aired = DateTime.tryParse(item.originallyAvailableAt ?? '');
          return [
            if (item.parentIndex != null && item.index != null)
              t.ng.seasonEpisode(season: item.parentIndex!, episode: item.index!),
            if (aired != null) DateFormat.yMMMd().format(aired),
            if (ratingInText) ?rating,
            ?runtime,
            ?leftText,
          ].join(separator);
        case MediaKind.show:
          final seasons = item.childCount ?? 0;
          final s = t.ng.s3c.detail;
          return [
            if (item.year != null) '${item.year}',
            if (ratingInText) ?rating,
            if (seasons > 0) seasons == 1 ? s.oneSeason : s.seasons(n: seasons),
            ?genre,
          ].join(separator);
        default:
          return [
            if (item.year != null) '${item.year}',
            if (ratingInText) ?rating,
            ?runtime,
            ?genre,
            ?leftText,
          ].join(separator);
      }
    }
    // R1: an episode pick carries its own synopsis, so its meta line names the episode ("S1 E5 - Title").
    if (item.kind == MediaKind.episode) {
      return [
        if (item.parentIndex != null && item.index != null)
          t.ng.seasonEpisode(season: item.parentIndex!, episode: item.index!),
        if ((item.title ?? '').isNotEmpty) item.title!,
        if (ratingInText) ?rating,
        ?leftText,
      ].join(separator);
    }
    return [
      if (item.year != null) '${item.year}',
      if (ratingInText) ?rating,
      if (runtime != null && item.kind == MediaKind.movie) runtime,
      ?genre,
      ?leftText,
    ].join(separator);
  }
}
