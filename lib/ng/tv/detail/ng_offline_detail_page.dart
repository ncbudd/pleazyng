import 'ng_title_shortcuts.dart';
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/episode_collection.dart';
import '../../../media/ids.dart';
import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../providers/download_provider.dart';
import '../../../providers/offline_watch_provider.dart';
import '../../../providers/watch_state_store.dart';
import '../../../services/watch_actions.dart';
import '../../../utils/download_deletion_confirmation.dart';
import '../../../utils/error_message_utils.dart';
import '../../../utils/formatters.dart';
import '../../../utils/snackbar_helper.dart';
import '../../../utils/video_player_navigation.dart';

import '../../../widgets/watched_indicator.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_kit_theme.dart';
import '../onboarding/ng_onb_page.dart';
import '../theme/ng_tokens.dart';
import 'ng_detail_parts.dart' show ngHideSpoiler;

/// Only choose among this profile's completed downloads from the selected server.
MediaItem? ngOfflineTarget(List<MediaItem> episodes, {String? episodeId, String? seasonId}) {
  final requested = episodeId == null ? null : episodes.where((e) => e.id == episodeId).firstOrNull;
  if (requested != null) return requested;
  final season = seasonId == null ? const <MediaItem>[] : episodes.where((e) => e.parentId == seasonId).toList();
  final pool = season.isNotEmpty ? season : episodes;
  return pool.where((e) => !e.isWatched && (e.viewOffsetMs ?? 0) > 0).firstOrNull ??
      pool.where((e) => !e.isWatched).firstOrNull ??
      pool.firstOrNull;
}

/// Native S5 Obsidian Cinema detail page for Offline / Downloaded movies,
/// shows, and episodes (replaces stock MediaDetailScreen fallback on TV).
class NgOfflineDetailPage extends StatefulWidget {
  const NgOfflineDetailPage({super.key, required this.item, this.initialEpisodeId, this.initialSeasonId});

  final MediaItem item;
  final String? initialEpisodeId;
  final String? initialSeasonId;

  @override
  State<NgOfflineDetailPage> createState() => _NgOfflineDetailPageState();
}

enum _AllEpisodesAction { cancel, watched, unwatched }

class _NgOfflineDetailPageState extends State<NgOfflineDetailPage> {
  String _formatBytes(int? bytes) {
    if (bytes == null || bytes <= 0) return '';
    if (bytes >= 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(1)} GB';
    }
    return '${(bytes / (1024 * 1024)).round()} MB';
  }

  List<MediaItem> _downloadedEpisodes(DownloadProvider downloads) {
    final item = widget.item;
    // Raw metadata includes incomplete downloads and ids can repeat across servers.
    final eps = switch (item.kind) {
      MediaKind.show => downloads.getDownloadedEpisodesForShow(item.globalKey).toList(),
      MediaKind.season =>
        downloads.downloadedEpisodes.where((ep) => ep.serverId == item.serverId && ep.parentId == item.id).toList(),
      _ => const <MediaItem>[],
    };
    if (eps.isEmpty) return eps;
    sortEpisodesByWatchOrder(eps);
    return eps;
  }

  bool _updating = false;

  Future<void> _confirmAllEpisodes(MediaItem item) async {
    if (_updating) return;
    // A parent built from a downloaded episode may lack the series aggregate.
    // Ask for an explicit state, with Cancel focused, rather than inferring it.
    final owner = context.read<OfflineWatchProvider>();
    final action = await showNgChoiceDialog<_AllEpisodesAction>(
      context,
      title: '${t.downloads.allEpisodes} · ${item.kind.label} · ${item.displayTitle}',
      options: [
        (_AllEpisodesAction.cancel, t.common.cancel),
        (_AllEpisodesAction.watched, t.tooltips.markAsWatched),
        (_AllEpisodesAction.unwatched, t.tooltips.markAsUnwatched),
      ],
    );
    if (!mounted || action == null || action == _AllEpisodesAction.cancel) return;
    if (widget.item.globalKey != item.globalKey || !identical(owner, context.read<OfflineWatchProvider?>())) return;
    await _setWatched(item, watched: action == _AllEpisodesAction.watched);
  }

  Future<void> _setWatched(MediaItem item, {required bool watched}) async {
    if (_updating) return;
    _updating = true;
    try {
      await WatchActions.setWatched(context, item, watched: watched, offline: true);
      if (!mounted) return;
      setState(() {});
      showSuccessSnackBar(context, watched ? t.messages.markedAsWatchedOffline : t.messages.markedAsUnwatchedOffline);
    } catch (error) {
      if (mounted) showErrorSnackBar(context, t.messages.errorLoading(error: localizedErrorReason(error)));
    } finally {
      _updating = false;
    }
  }

  Future<void> _play(MediaItem target, {bool fromStart = false}) async {
    await navigateToVideoPlayer(
      context,
      metadata: fromStart ? target.copyWith(viewOffsetMs: 0) : target,
      isOffline: true,
      resolveWatchState: !fromStart,
    );
    if (mounted) setState(() {});
  }

  Future<void> _deleteDownload(DownloadProvider downloads, MediaItem target, {bool popAfter = true}) async {
    if (!await requestDownloadDeletionPin(context) || !mounted) return;
    final confirmed = await showNgConfirm(
      context,
      title: t.downloads.deleteDownload,
      body: t.downloads.deleteConfirm(title: target.displayTitle),
      confirmLabel: t.ng.b6.downloads.deleteConfirm,
      keepLabel: t.ng.b6.downloads.deleteKeep,
      destructive: true,
      confirmIcon: 'trash',
    );
    if (!confirmed || !mounted) return;
    await downloads.deleteDownload(target.globalKey);
    if (mounted && popAfter) {
      Navigator.of(context).maybePop(true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final downloads = context.watch<DownloadProvider>();
    final store = context.watch<WatchStateStore?>();
    final item = store?.apply(widget.item) ?? widget.item;
    final size = MediaQuery.sizeOf(context);
    final episodes = [for (final e in _downloadedEpisodes(downloads)) store?.apply(e) ?? e];
    final isContainer = item.kind == MediaKind.show || item.kind == MediaKind.season;
    // DownloadProvider applies local watch patches, including unsynced progress.
    final primaryPlay = isContainer
        ? ngOfflineTarget(episodes, episodeId: widget.initialEpisodeId, seasonId: widget.initialSeasonId)
        : item;
    final sizes = downloads.downloadSizes;
    final bytes = isContainer
        ? episodes.fold<int>(0, (acc, ep) => acc + (sizes[ep.globalKey] ?? 0))
        : sizes[item.globalKey];
    final sizeLabel = _formatBytes(bytes);

    final artPath = !ngHideSpoiler(item) && item.serverId != null
        ? downloads.getArtworkLocalPath(ServerId(item.serverId!), item.artPath ?? item.thumbPath)
        : null;
    final hasOffset = (primaryPlay?.viewOffsetMs ?? 0) > 0 && !primaryPlay!.isWatched;

    final metaParts = <String>[
      if (item.year != null) '${item.year}',
      if (item.durationMs != null && item.durationMs! > 0) formatDurationTextual(item.durationMs!),
      if (item.contentRating != null && item.contentRating!.isNotEmpty) item.contentRating!,
      if (isContainer && episodes.isNotEmpty) '${t.downloads.title} · ${episodes.length}',
      if (isContainer && primaryPlay != null)
        [
          if (primaryPlay.parentIndex != null) 'S${primaryPlay.parentIndex}',
          if (primaryPlay.index != null) 'E${primaryPlay.index}',
          primaryPlay.title ?? primaryPlay.displayTitle,
        ].join(' '),
    ];

    return Scaffold(
      backgroundColor: tokens.base,
      body: Stack(
        fit: StackFit.expand,
        children: [
          if (artPath != null && File(artPath).existsSync())
            Positioned(
              top: 0,
              left: 0,
              right: 0,
              height: size.height * 0.72,
              child: Image.file(File(artPath), fit: BoxFit.cover, cacheWidth: 1280),
            ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: [
                    tokens.base.withValues(alpha: 0.96),
                    tokens.base.withValues(alpha: 0.78),
                    tokens.base.withValues(alpha: 0.30),
                  ],
                  stops: const [0.0, 0.48, 1.0],
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [Colors.transparent, tokens.base.withValues(alpha: 0.65), tokens.base],
                  stops: const [0.0, 0.56, 0.86],
                ),
              ),
            ),
          ),
          const Positioned(top: 24, right: 36, child: NgClock()),
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(56, 76, 56, 48),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: size.width * 0.60),
                  child: Text(
                    item.displayTitle,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: NgKit.text(38, 44, tokens.textPrimary, weight: FontWeight.w700),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: tokens.restFill,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: tokens.hairline),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          WatchedCheck(item: item),
                          NgGlyph('download', size: 13, color: tokens.textPrimary),
                          const SizedBox(width: 6),
                          Text(
                            sizeLabel.isNotEmpty ? 'Downloaded · $sizeLabel' : 'Downloaded',
                            style: NgKit.text(12.5, 16, tokens.textPrimary, weight: FontWeight.w600),
                          ),
                        ],
                      ),
                    ),
                    if (metaParts.isNotEmpty)
                      Text(
                        metaParts.join(' · '),
                        style: NgKit.text(13.5, 18, tokens.textSecondary, weight: FontWeight.w500),
                      ),
                  ],
                ),
                if (!ngHideSpoiler(item) && item.summary != null && item.summary!.trim().isNotEmpty) ...[
                  const SizedBox(height: 14),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: size.width * 0.54),
                    child: Text(
                      item.summary!.trim(),
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: NgKit.text(14.5, 22, tokens.textSecondary, weight: FontWeight.w400),
                    ),
                  ),
                ],
                const SizedBox(height: 24),
                Wrap(
                  spacing: 12,
                  runSpacing: 10,
                  children: [
                    if (primaryPlay == null)
                      Text(t.downloads.noDownloads)
                    else
                      _OfflinePill(
                        autofocus: true,
                        glyph: 'play',
                        label: hasOffset ? t.ng.s3c.detail.resume : t.ng.s3c.detail.play,
                        primary: true,
                        onPressed: () => unawaited(_play(primaryPlay)),
                      ),
                    if (NgWatchlistButton.available(context, item)) NgWatchlistButton(item: item, height: 40),
                    if (primaryPlay != null && hasOffset)
                      _OfflinePill(
                        glyph: 'restart',
                        label: t.ng.s3c.detail.startOver,
                        onPressed: () => unawaited(_play(primaryPlay, fromStart: true)),
                      ),
                    if (primaryPlay != null && primaryPlay.serverId != null)
                      _OfflinePill(
                        glyph: 'check',
                        label: primaryPlay.isWatched ? t.tooltips.markAsUnwatched : t.tooltips.markAsWatched,
                        onPressed: () => unawaited(_setWatched(primaryPlay, watched: !primaryPlay.isWatched)),
                      ),
                    if (isContainer && primaryPlay != null && item.serverId != null)
                      _OfflinePill(
                        glyph: 'check',
                        label: t.downloads.allEpisodes,
                        onPressed: () => unawaited(_confirmAllEpisodes(item)),
                      ),
                    if (!isContainer)
                      _OfflinePill(
                        glyph: 'trash',
                        label: t.downloads.deleteDownload,
                        destructive: true,
                        onPressed: () => unawaited(_deleteDownload(downloads, item)),
                      ),
                  ],
                ),
                if (episodes.isNotEmpty) ...[
                  const SizedBox(height: 36),
                  Text(
                    t.downloads.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: NgKit.text(16, 22, tokens.textPrimary, weight: FontWeight.w600),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    height: 176,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: episodes.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 14),
                      itemBuilder: (context, i) {
                        final ep = episodes[i];
                        final epArt = !ngHideSpoiler(ep) && ep.serverId != null
                            ? downloads.getArtworkLocalPath(ServerId(ep.serverId!), ep.thumbPath)
                            : null;
                        final epSize = _formatBytes(sizes[ep.globalKey]);
                        final se = [
                          if (ep.parentIndex != null) 'S${ep.parentIndex}',
                          if (ep.index != null) 'E${ep.index}',
                        ].join(' ');
                        return _OfflineEpisodeCard(
                          item: ep,
                          artPath: epArt,
                          title: [se, ep.title ?? ''].where((s) => s.isNotEmpty).join(' · '),
                          subtitle: epSize,
                          onPlay: () => unawaited(_play(ep)),
                        );
                      },
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OfflinePill extends StatefulWidget {
  const _OfflinePill({
    required this.glyph,
    required this.label,
    required this.onPressed,
    this.autofocus = false,
    this.primary = false,
    this.destructive = false,
  });

  final String glyph;
  final String label;
  final VoidCallback onPressed;
  final bool autofocus;
  final bool primary;
  final bool destructive;

  @override
  State<_OfflinePill> createState() => _OfflinePillState();
}

class _OfflinePillState extends State<_OfflinePill> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final bg = _focused ? tokens.accent : (widget.primary ? tokens.currentFill : tokens.restFillOverArt);
    final fg = _focused ? tokens.accentInk : (widget.destructive ? NgKit.error : tokens.textPrimary);

    return Focus(
      autofocus: widget.autofocus,
      onFocusChange: (f) {
        if (_focused != f) setState(() => _focused = f);
      },
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select || event.logicalKey == LogicalKeyboardKey.enter)) {
          widget.onPressed();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onPressed,
        child: AnimatedScale(
          scale: _focused ? 1.04 : 1.0,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 140),
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _focused ? Colors.transparent : tokens.hairline),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                NgGlyph(widget.glyph, size: 16, color: fg),
                const SizedBox(width: 8),
                Text(widget.label, style: NgKit.text(14, 18, fg, weight: FontWeight.w600)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _OfflineEpisodeCard extends StatefulWidget {
  final MediaItem item;
  const _OfflineEpisodeCard({
    required this.item,
    required this.artPath,
    required this.title,
    required this.subtitle,
    required this.onPlay,
  });

  final String? artPath;
  final String title;
  final String subtitle;
  final VoidCallback onPlay;

  @override
  State<_OfflineEpisodeCard> createState() => _OfflineEpisodeCardState();
}

class _OfflineEpisodeCardState extends State<_OfflineEpisodeCard> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return Focus(
      onFocusChange: (f) {
        if (_focused != f) setState(() => _focused = f);
      },
      onKeyEvent: (_, event) {
        if (event is KeyDownEvent &&
            (event.logicalKey == LogicalKeyboardKey.select || event.logicalKey == LogicalKeyboardKey.enter)) {
          widget.onPlay();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: GestureDetector(
        onTap: widget.onPlay,
        child: SizedBox(
          width: 210,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 140),
                height: 118,
                width: 210,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _focused ? tokens.accent : tokens.hairline, width: _focused ? 2.5 : 1),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: WatchedArtwork(
                    item: widget.item,
                    child: widget.artPath != null && File(widget.artPath!).existsSync()
                        ? Image.file(File(widget.artPath!), fit: BoxFit.cover, cacheWidth: 420)
                        : ColoredBox(
                            color: tokens.panelSurface,
                            child: Center(child: NgGlyph('film', size: 26, color: tokens.textTertiary)),
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                widget.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NgKit.text(13, 18, tokens.textPrimary, weight: FontWeight.w600),
              ),
              if (widget.subtitle.isNotEmpty)
                Text(
                  widget.subtitle,
                  maxLines: 1,
                  style: NgKit.text(11.5, 16, tokens.textTertiary, weight: FontWeight.w500),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
