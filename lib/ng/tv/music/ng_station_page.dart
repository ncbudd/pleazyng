import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../services/music/music_station.dart';
import '../../../widgets/watched_indicator.dart';
import '../../core/music/ng_station_model.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';
import '../kit/ng_states.dart';
import '../theme/ng_tokens.dart';
import 'ng_music_form.dart';
import 'ng_music_parts.dart';
import 'ng_station_source.dart';

/// Opens the New station page (`mus-08`); with [station] it edits that station.
Future<void> showNgStation(BuildContext context, {NgStationSource? source, MusicStation? station}) async {
  final owned = source == null;
  final data = source ?? AppNgStationSource(context, station: station);
  try {
    await Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => NgStationPage(source: data)));
  } finally {
    if (owned && data is ChangeNotifier) (data as ChangeNotifier).dispose();
  }
}

/// The station builder: quick starts and filters, the few settings, a taste of the songs, then start or save.
/// Keith's recipe, preview, download and delete sit under it.
class NgStationPage extends StatefulWidget {
  const NgStationPage({super.key, required this.source, this.artworkFor});

  final NgStationSource source;

  /// Replaces the server pictures (tests).
  final Widget? Function(NgStationTrack track)? artworkFor;

  @override
  State<NgStationPage> createState() => _NgStationPageState();
}

class _NgStationPageState extends State<NgStationPage> {
  @override
  void initState() {
    super.initState();
    widget.source.addListener(_changed);
  }

  @override
  void dispose() {
    widget.source.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  String _sortLabel(String sort) => switch (sort) {
    'random' => t.common.shuffle,
    'title' => t.libraries.sortLabels.title,
    'addedAt' => t.libraries.sortLabels.dateAdded,
    'viewCount' => t.libraries.sortLabels.playCount,
    'lastViewedAt' => t.libraries.sortLabels.datePlayed,
    'rating' => t.libraries.sortLabels.rating,
    _ => t.libraries.sortLabels.releaseDate,
  };

  String _hours(int hours) => hours == 0 ? t.common.off : t.ng.b11.music.stationHours(n: hours);

  Future<void> _number(String title, int current, void Function(int) set, {int min = 0, int? max}) async {
    final text = await showNgInputDialog(context, title: title, initial: '$current', placeholder: '0');
    if (text == null) return;
    final n = int.tryParse(text.trim());
    if (n == null) return;
    set(n.clamp(min, max ?? 1 << 30));
  }

  Future<void> _name(NgStationSnapshot snap) async {
    final text = await showNgInputDialog(
      context,
      title: t.ng.b11.music.stationName,
      initial: snap.title,
      placeholder: t.musicExperience.saveRecipe,
      required: false,
    );
    if (text != null) widget.source.setTitle(text);
  }

  Future<void> _pickLibrary(NgStationSnapshot snap) async {
    if (snap.libraries.isEmpty) return;
    final key = await showNgChoiceDialog<String>(
      context,
      title: t.musicExperience.source,
      options: [for (final l in snap.libraries) (l.key, l.label)],
      current: snap.libraryKey,
    );
    if (key != null) widget.source.setLibrary(key);
  }

  Future<void> _pickSort(NgStationSnapshot snap) async {
    final sort = await showNgChoiceDialog<String>(
      context,
      title: t.ng.b11.music.stationSort,
      options: [for (final s in ngStationSorts) (s, _sortLabel(s))],
      current: snap.sort,
    );
    if (sort != null) widget.source.setSort(sort);
  }

  Future<void> _pickRefresh(NgStationSnapshot snap) async {
    final values = <int>{0, 6, 12, 24, 48, 168, snap.refreshHours}.toList()..sort();
    final hours = await showNgChoiceDialog<int>(
      context,
      title: t.ng.b11.music.stationRefresh,
      options: [for (final h in values) (h, _hours(h))],
      current: snap.refreshHours,
    );
    if (hours != null) widget.source.setRefreshHours(hours);
  }

  Future<void> _start() async {
    final s = widget.source;
    if (s.snapshot.preview.isEmpty) await s.preview();
    if (s.snapshot.preview.isNotEmpty) await s.play();
  }

  Future<void> _delete() async {
    final m = t.ng.b11.music;
    final sure = await showNgConfirm(
      context,
      title: m.stationDeleteTitle,
      body: m.stationDeleteBody,
      confirmLabel: t.common.delete,
      keepLabel: t.common.cancel,
      destructive: true,
    );
    if (!sure || !mounted) return;
    if (await widget.source.delete() && mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final m = t.ng.b11.music;
    final tokens = NgTokens.of(context);
    final s = widget.source;
    final snap = s.snapshot;
    final library = snap.libraries.where((l) => l.key == snap.libraryKey).firstOrNull;
    final ready = snap.libraryKey != null && !snap.busy;
    return NgFormPage(
      name: 'music-station',
      title: snap.isEdit ? m.stationEditTitle : m.stationTitle,
      subtitle: m.stationSub,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            flex: 3,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(padding: const EdgeInsets.only(left: 4, bottom: 8), child: NgGroupLabel(m.stationStartsFrom)),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  children: [
                    for (final p in snap.presets)
                      NgChip(
                        autofocus: p == snap.presets.first,
                        key: ValueKey('ng-station-preset-${p.id}'),
                        label: p.label,
                        chosen: p.chosen,
                        icon: p.chosen ? 'check' : null,
                        enabled: !snap.busy,
                        onPressed: () => s.applyPreset(p.id),
                      ),
                    NgChip(
                      key: const ValueKey('ng-station-rules'),
                      label: m.stationRules(n: snap.filterCount),
                      enabled: ready,
                      onPressed: () => unawaited(s.editFilters(context)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Expanded(
                  child: NgSheetList(
                    fadeColor: tokens.base,
                    children: [
                      NgRow(
                        key: const ValueKey('ng-station-source'),
                        label: t.musicExperience.source,
                        end: NgRowEnd.value(library?.label ?? t.common.notAvailable),
                        onPressed: () => unawaited(_pickLibrary(snap)),
                      ),
                      NgRow(
                        key: const ValueKey('ng-station-sort'),
                        label: m.stationSort,
                        end: NgRowEnd.value(_sortLabel(snap.sort)),
                        onPressed: () => unawaited(_pickSort(snap)),
                      ),
                      if (snap.sort != 'random')
                        NgRow(
                          key: const ValueKey('ng-station-order'),
                          label: m.stationOrder,
                          end: NgRowEnd.value(snap.descending ? '9 → 0' : '0 → 9', chevron: false),
                          onPressed: () => s.setDescending(!snap.descending),
                        ),
                      NgSwitchRow(
                        key: const ValueKey('ng-station-albums'),
                        label: t.musicTools.albumBlocks,
                        value: snap.albums,
                        onChanged: snap.busy ? null : s.setAlbums,
                      ),
                      NgRow(
                        key: const ValueKey('ng-station-limit'),
                        label: t.musicExperience.trackLimit,
                        end: NgRowEnd.value('${snap.limit}'),
                        onPressed: () =>
                            unawaited(_number(t.musicExperience.trackLimit, snap.limit, s.setLimit, min: 1)),
                      ),
                      NgRow(
                        key: const ValueKey('ng-station-minutes'),
                        label: '${t.musicTools.minutes} (0–4320)',
                        end: NgRowEnd.value('${snap.minutes}'),
                        onPressed: () =>
                            unawaited(_number(t.musicTools.minutes, snap.minutes, s.setMinutes, max: 4320)),
                      ),
                      NgRow(
                        key: const ValueKey('ng-station-storage'),
                        label: t.musicTools.storageBudget,
                        end: NgRowEnd.value('${snap.storage}'),
                        onPressed: () => unawaited(_number(t.musicTools.storageBudget, snap.storage, s.setStorage)),
                      ),
                      NgRow(
                        key: const ValueKey('ng-station-refresh'),
                        label: m.stationRefresh,
                        end: NgRowEnd.value(_hours(snap.refreshHours)),
                        onPressed: () => unawaited(_pickRefresh(snap)),
                      ),
                      if (snap.refreshHours > 0)
                        NgSwitchRow(
                          key: const ValueKey('ng-station-wifi'),
                          label: t.settings.downloadOnWifiOnly,
                          value: snap.wifiOnly,
                          onChanged: s.setWifiOnly,
                        ),
                      NgSwitchRow(
                        key: const ValueKey('ng-station-continue'),
                        label: t.musicTools.continueStation,
                        value: snap.continuous,
                        onChanged: snap.busy ? null : s.setContinuous,
                      ),
                      NgSwitchRow(
                        key: const ValueKey('ng-station-pin'),
                        label: t.musicTools.pinToHome,
                        value: snap.pinned,
                        enabled: snap.canPin && !snap.busy,
                        onChanged: s.setPinned,
                      ),
                      NgRow(
                        key: const ValueKey('ng-station-name'),
                        label: m.stationName,
                        end: NgRowEnd.value(snap.title.isEmpty ? m.promptNotSet : snap.title),
                        onPressed: () => unawaited(_name(snap)),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    NgPill(
                      key: const ValueKey('ng-station-start'),
                      label: m.stationStart,
                      icon: 'play',
                      busy: snap.busy,
                      enabled: ready,
                      onPressed: () => unawaited(_start()),
                    ),
                    const SizedBox(width: 10),
                    NgPill(
                      key: const ValueKey('ng-station-save'),
                      label: snap.saved ? m.promptSaved : m.stationSaveOnly,
                      icon: snap.saved ? 'check' : null,
                      enabled: ready,
                      onPressed: () => unawaited(s.save()),
                    ),
                    const SizedBox(width: 10),
                    NgPill(
                      key: const ValueKey('ng-station-cancel'),
                      label: t.common.cancel,
                      onPressed: () => Navigator.of(context).maybePop(),
                    ),
                    if (snap.isEdit) ...[
                      const SizedBox(width: 10),
                      NgPill(
                        key: const ValueKey('ng-station-delete'),
                        label: t.common.delete,
                        icon: 'trash',
                        destructive: true,
                        enabled: !snap.busy,
                        onPressed: () => unawaited(_delete()),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 28),
          SizedBox(width: 320, child: _taste(snap, tokens)),
        ],
      ),
    );
  }

  Widget _taste(NgStationSnapshot snap, NgTokens tokens) {
    final m = t.ng.b11.music;
    final s = widget.source;
    return NgSurfaceBox(
      height: 360,
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: NgGroupLabel(m.stationTaste)),
              NgPill(
                key: const ValueKey('ng-station-preview'),
                label: t.common.preview,
                small: true,
                enabled: snap.libraryKey != null && !snap.busy,
                onPressed: () => unawaited(s.preview()),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Expanded(
            child: snap.error != null
                ? NgStateBlock(icon: 'alert', kind: NgStateKind.error, title: snap.error!)
                : snap.preview.isEmpty
                ? Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      snap.busy ? m.promptWorking : m.stationNoPreview,
                      style: NgKit.text(14, 20, tokens.textTertiary, weight: FontWeight.w500),
                    ),
                  )
                : NgSheetList(
                    fadeColor: NgKit.dialogSurface,
                    children: [
                      for (final track in snap.preview)
                        NgRow(
                          key: ValueKey('ng-station-track-${track.key}'),
                          label: track.title,
                          caption: track.artist,
                          small: true,
                          height: 52,
                          leading: WatchedArtwork(
                            item: track.item,
                            showProgress: false,
                            child: NgMusicCover(
                              path: track.artPath,
                              serverId: track.serverId,
                              size: 36,
                              artwork: widget.artworkFor?.call(track),
                            ),
                          ),
                          onPressed: snap.busy ? null : () => unawaited(s.play(startKey: track.key)),
                        ),
                    ],
                  ),
          ),
          if (snap.preview.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: NgPill(
                key: const ValueKey('ng-station-download'),
                label: t.musicExperience.download,
                icon: 'down',
                small: true,
                enabled: !snap.busy && !snap.previewOffline,
                onPressed: () => unawaited(s.download()),
              ),
            ),
        ],
      ),
    );
  }
}
