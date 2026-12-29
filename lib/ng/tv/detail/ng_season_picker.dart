import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../providers/watch_state_store.dart';
import '../../../widgets/watched_indicator.dart';
import '../home/ng_captions.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';

/// Up to this many seasons (Specials come on top) keep their tabs; more get one "Season N" pill that opens the
/// picker sheet (anime with twenty seasons would otherwise run off the page, and the D-pad would have to walk them
/// one by one).
const int ngSeasonTabsMax = 6;

/// "Season 3", the season's own title, or "Specials".
String ngSeasonLabel(MediaItem season, int index) {
  final s = t.ng.s3c.detail;
  return season.index == 0 ? s.specials : (season.title ?? s.season(n: season.index ?? index + 1));
}

/// The season choice of the show and season pages: tabs (with their episode counts) for up to [ngSeasonTabsMax]
/// seasons, else one compact pill named for the chosen season that opens [showNgSeasonPicker]. [trailing] widgets
/// follow on the same line (the show page's season facts).
class NgSeasonSwitcher extends StatelessWidget {
  const NgSeasonSwitcher({
    super.key,
    required this.seasons,
    required this.selected,
    this.labelIndex,
    required this.tabNode,
    required this.pillNode,
    required this.onSelected,
    this.onOpen,
    this.trailing = const [],
  });

  final List<MediaItem> seasons;
  final int selected;

  /// The season the picker pill names while it differs from [selected] (the focused strip card's season).
  final int? labelIndex;

  /// The focus node of a season's tab (used in tab mode).
  final FocusNode Function(MediaItem season) tabNode;

  /// The pill's focus node (used in picker mode).
  final FocusNode pillNode;
  final ValueChanged<int> onSelected;

  /// OK on a tab (after choosing it): the show page opens the season page. Not used by the picker pill.
  final VoidCallback? onOpen;
  final List<Widget> trailing;

  /// Whether [seasons] collapse into the picker pill: more than [ngSeasonTabsMax] numbered seasons.
  static bool picker(List<MediaItem> seasons) => seasons.where((s) => s.index != 0).length > ngSeasonTabsMax;

  @override
  Widget build(BuildContext context) {
    final many = picker(seasons);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      clipBehavior: Clip.none,
      child: Row(
        children: [
          if (many)
            Padding(
              // Rests on the text edge: a tab keeps 6 dp inside its own box.
              padding: const EdgeInsets.only(left: 6),
              child: WatchedStatus(
                item: context.withFreshWatchState(seasons[(labelIndex ?? selected).clamp(0, seasons.length - 1)]),
                builder: (watched) => NgPill(
                  icon: watched ? 'check' : null,
                  key: const ValueKey('season-picker'),
                  label: ngSeasonLabel(
                    seasons[(labelIndex ?? selected).clamp(0, seasons.length - 1)],
                    labelIndex ?? selected,
                  ),
                  trailingIcon: 'down',
                  small: true,
                  focusNode: pillNode,
                  onPressed: () =>
                      unawaited(showNgSeasonPicker(context, seasons: seasons, selected: selected, onPick: onSelected)),
                ),
              ),
            )
          else
            // S5: plain underline tabs with their counts; the page draws the hairline under the row.
            Padding(
              padding: const EdgeInsets.all(3),
              child: Row(
                children: [
                  for (final (i, season) in seasons.indexed) ...[
                    if (i > 0) const SizedBox(width: 6),
                    WatchedCheck(item: season),
                    NgTab(
                      glass: true,
                      label: ngSeasonLabel(season, i),
                      count: season.leafCount == null ? null : '${season.leafCount}',
                      chosen: i == selected,
                      focusNode: tabNode(season),
                      onSelected: () => onSelected(i),
                      onOpen: onOpen,
                    ),
                  ],
                ],
              ),
            ),
          ...trailing,
        ],
      ),
    );
  }
}

/// The season picker (dlg-03 picker sheet): a 300 wide side sheet listing every season with its episode count,
/// opening on the chosen one; OK picks it and closes, Back closes.
Future<void> showNgSeasonPicker(
  BuildContext context, {
  required List<MediaItem> seasons,
  required int selected,
  required ValueChanged<int> onPick,
}) async {
  final picked = await showNgOverlay<int>(
    context,
    name: 'ng-season-picker',
    dim: NgKit.sheetDim,
    motion: NgOverlayMotion.fromRight,
    builder: (sheet) => NgSheetFrame(
      title: t.ng.s3c.detail.chooseSeason,
      width: 300,
      child: NgSheetList(
        // Rows are 32 tall with a 2 gap; open with the chosen season a few rows down.
        initialOffset: ((selected - 3) * 34.0).clamp(0.0, double.infinity),
        children: [
          for (final (i, season) in seasons.indexed)
            Builder(
              builder: (context) => WatchedStatus(
                item: context.withFreshWatchState(season),
                builder: (watched) => NgChoiceRow(
                  icon: watched ? 'check' : null,
                  key: ValueKey('season-choice-$i'),
                  label: [
                    ngSeasonLabel(season, i),
                    if (season.leafCount != null)
                      season.leafCount == 1
                          ? t.ng.s3c.detail.oneEpisode
                          : t.ng.s3c.detail.episodeCount(n: season.leafCount!),
                  ].join(NgCaptions.separator),
                  chosen: i == selected,
                  autofocus: i == selected,
                  onPressed: () => Navigator.of(sheet).pop(i),
                ),
              ),
            ),
        ],
      ),
    ),
  );
  if (picked != null && picked != selected) onPick(picked);
}
