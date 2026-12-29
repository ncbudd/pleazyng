import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../i18n/strings.g.dart';
import '../media/media_item.dart';
import '../media/media_item_types.dart';
import '../media/media_kind.dart';
import '../providers/watch_state_store.dart';
import '../services/settings_service.dart';
import '../theme/mono_tokens.dart';
import 'app_icon.dart';
import 'media_progress_bar.dart';
import 'unwatched_count_badge.dart';
import 'settings_builder.dart';

/// Size preset for [WatchedIndicator]: [standard] for grid/poster cards,
/// [compact] for dense surfaces (folder tree rows, episode thumbnails).
/// Add a preset here instead of hand-rolling a new overlay variant.
enum WatchedIndicatorSize {
  standard(
    checkInset: 4,
    checkPadding: 4,
    checkIconSize: 16,
    badgeSize: 24,
    badgeFontSize: 12,
    barRadius: 8,
    barMinHeight: 4,
  ),
  compact(
    checkInset: 3,
    checkPadding: 2,
    checkIconSize: 12,
    badgeSize: 20,
    badgeFontSize: 10,
    barRadius: 6,
    barMinHeight: 3,
  );

  const WatchedIndicatorSize({
    required this.checkInset,
    required this.checkPadding,
    required this.checkIconSize,
    required this.badgeSize,
    required this.badgeFontSize,
    required this.barRadius,
    required this.barMinHeight,
  });

  final double checkInset;
  final double checkPadding;
  final double checkIconSize;
  final double badgeSize;
  final double badgeFontSize;
  final double barRadius;
  final double barMinHeight;
}

/// Personal watch state belongs to a title, never a portrait or a photo.
bool supportsWatchIndicator(MediaItem item) => item.kind != MediaKind.artist && !item.kind.isPhotoContent;

/// For captions and text-only rows that need the same completion rule as artwork.
/// Pass the resolved item when a parent also uses its progress or spoiler state.
class WatchedStatus extends StatelessWidget {
  const WatchedStatus({super.key, required this.item, required this.builder});

  final MediaItem item;
  final Widget Function(bool watched) builder;

  @override
  Widget build(BuildContext context) {
    if (!supportsWatchIndicator(item) || item.isUnwatchedOrInProgress) return builder(false);
    return _whenEnabled(builder);
  }
}

Widget _whenEnabled(Widget Function(bool) builder) {
  if (SettingsService.instanceOrNull == null) return builder(true);
  return SettingValueBuilder<bool>(
    pref: SettingsService.showWatchedIndicators,
    builder: (_, enabled, _) => builder(enabled),
  );
}

/// A completed file or publication has no server MediaItem. Use the same
/// visual and live preference as a completed library title.
class WatchedBadge extends StatelessWidget {
  const WatchedBadge({super.key, this.size = WatchedIndicatorSize.compact, this.label, this.hidden});
  final String? label;
  final Widget? hidden;
  final WatchedIndicatorSize size;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = theme.extension<MonoTokens>();
    return _whenEnabled(
      (visible) => visible
          ? Semantics(
              label: label ?? t.ng.s3c.list.watched,
              child: Container(
                padding: EdgeInsets.all(size.checkPadding),
                decoration: BoxDecoration(
                  color: palette?.text ?? theme.colorScheme.onSurface,
                  shape: BoxShape.circle,
                  boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.3), blurRadius: 4)],
                ),
                child: AppIcon(
                  Symbols.check_rounded,
                  fill: 1,
                  color: palette?.bg ?? theme.colorScheme.surface,
                  size: size.checkIconSize,
                ),
              ),
            )
          : hidden ?? const SizedBox.shrink(),
    );
  }
}

/// For artwork whose completion comes from the profile's local progress store.
class CompletedArtwork extends StatelessWidget {
  const CompletedArtwork({super.key, required this.finished, required this.child, this.label});
  final bool finished;
  final Widget child;
  final String? label;

  @override
  Widget build(BuildContext context) {
    if (!finished) return child;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        Positioned(
          top: 3,
          left: 3,
          child: IgnorePointer(child: WatchedBadge(label: label)),
        ),
      ],
    );
  }
}

/// A compact completion mark for rows without a poster or still.
class WatchedCheck extends StatelessWidget {
  const WatchedCheck({super.key, required this.item});
  final MediaItem item;

  @override
  Widget build(BuildContext context) => WatchedStatus(
    item: context.withFreshWatchState(item),
    builder: (visible) => visible
        ? Padding(
            padding: const EdgeInsetsDirectional.only(end: 6),
            child: AppIcon(Symbols.check_rounded, size: 16, semanticLabel: t.ng.s3c.list.watched),
          )
        : const SizedBox.shrink(),
  );
}

/// A flexible label for lists which already use both icon slots (ranking,
/// menus, reorder handles). No space is reserved for a hidden check.
class WatchedLabel extends StatelessWidget {
  const WatchedLabel({super.key, required this.item, required this.child});

  final MediaItem item;
  final Widget child;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      WatchedCheck(item: item),
      Flexible(child: child),
    ],
  );
}

/// Wrap the complete image (including placeholders and spoiler blur), leaving
/// layout, focus and gestures to the underlying card. Never decorate backdrops.
class WatchedArtwork extends StatelessWidget {
  const WatchedArtwork({super.key, required this.item, required this.child, this.showProgress = true});

  final MediaItem? item;
  final Widget child;
  final bool showProgress;

  @override
  Widget build(BuildContext context) {
    final media = item;
    if (media == null || !supportsWatchIndicator(media)) return child;
    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        Positioned.fill(
          child: WatchedIndicator.compact(item: context.withFreshWatchState(media), showProgress: showProgress),
        ),
      ],
    );
  }
}

/// Watched check, remaining episode count and progress for resolved media.
/// Compact TV cards use the left corner, clear of the quality and selection badges.
class WatchedIndicator extends StatelessWidget {
  final MediaItem item;
  final WatchedIndicatorSize size;

  /// Overrides the settings read for the unwatched-count pill — pass it when
  /// the caller already watches [SettingsService.showUnwatchedCount] so pill
  /// visibility updates reactively with the caller's rebuilds.
  final bool? showUnwatchedCount;
  final bool showProgress;
  final bool topLeft;

  const WatchedIndicator({
    super.key,
    required this.item,
    this.size = WatchedIndicatorSize.standard,
    this.showUnwatchedCount,
    this.showProgress = true,
    this.topLeft = false,
  });

  const WatchedIndicator.compact({Key? key, required MediaItem item, bool showProgress = false})
    : this(key: key, item: item, size: WatchedIndicatorSize.compact, topLeft: true, showProgress: showProgress);

  @override
  Widget build(BuildContext context) {
    if (!supportsWatchIndicator(item)) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final palette = theme.extension<MonoTokens>();
    final inset = size.checkInset;
    final hasActiveProgress = item.hasActiveProgress;
    final unwatched = item.unwatchedCount;
    final barRadius = BorderRadius.only(
      bottomLeft: Radius.circular(size.barRadius),
      bottomRight: Radius.circular(size.barRadius),
    );

    Widget corner(Widget child) =>
        Positioned(top: inset, left: topLeft ? inset : null, right: topLeft ? null : inset, child: child);

    Widget countBadge(int count) {
      Widget badge(bool show) => show
          ? UnwatchedCountBadge(count: count, size: size.badgeSize, fontSize: size.badgeFontSize)
          : const SizedBox.shrink();
      if (showUnwatchedCount case final show?) return badge(show);
      if (SettingsService.instanceOrNull == null) return badge(false);
      return SettingValueBuilder<bool>(pref: SettingsService.showUnwatchedCount, builder: (_, show, _) => badge(show));
    }

    return IgnorePointer(
      child: Stack(
        children: [
          if (!item.isUnwatchedOrInProgress) corner(WatchedBadge(size: size)),
          if (!item.isWatched &&
              (item.kind == MediaKind.show || item.kind == MediaKind.season) &&
              unwatched != null &&
              unwatched > 0)
            corner(countBadge(unwatched)),
          // Progress bar for partially watched content (episodes/movies)
          if (showProgress && hasActiveProgress)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: ClipRRect(
                borderRadius: barRadius,
                child: MediaProgressBar(
                  viewOffset: item.viewOffsetMs!,
                  duration: item.durationMs!,
                  minHeight: size.barMinHeight,
                ),
              ),
            ),
          // Progress bar for seasons (viewed leaves / total leaves).
          if (showProgress && item.isSeason && item.isPartiallyWatched)
            Positioned(
              bottom: 0,
              left: 0,
              right: 0,
              child: ClipRRect(
                borderRadius: barRadius,
                child: LinearProgressIndicator(
                  value: item.leafWatchFraction,
                  backgroundColor: palette?.outline ?? theme.colorScheme.outline,
                  valueColor: AlwaysStoppedAnimation<Color>(Theme.of(context).colorScheme.primary),
                  minHeight: size.barMinHeight,
                ),
              ),
            ),
        ],
      ),
    );
  }
}
