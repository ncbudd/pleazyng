import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../focus/focusable_action_bar.dart';
import '../i18n/strings.g.dart';
import '../media/catalog_item_ref.dart';
import '../media/media_item.dart';
import '../media/media_item_merge.dart';
import '../media/media_item_types.dart';
import '../media/title_copies.dart';
import '../utils/external_ids.dart';
import '../utils/media_copy_label.dart';
import '../utils/media_quality_labels.dart';
import 'horizontal_scroll_with_arrows.dart';

typedef TitleCopyChoice = ({MediaItem item, int index});

/// Sort individual versions without changing the index that playback expects.
/// Each show's seasons belong to its server, so a show has one entry per copy.
List<TitleCopyChoice> titleCopyChoices(MediaItem primary, Iterable<MediaItem> matches) {
  final ids = ExternalIds.fromMediaMetadata(primary.raw, primary.guid);
  final copies = mergeLibraryCopies(
    matches.where(
      (item) =>
          item.kind == primary.kind &&
          !item.isCatalogItem &&
          (item.serverId?.trim().isNotEmpty ?? false) &&
          (!primary.isEpisode ||
              (primary.parentIndex != null &&
                  primary.index != null &&
                  primary.parentIndex == item.parentIndex &&
                  primary.index == item.index)) &&
          !contradicts(ids, ExternalIds.fromMediaMetadata(item.raw, item.guid)),
    ),
    [primary],
  );
  final choices = <TitleCopyChoice>[];
  for (final item in copies) {
    final versions = item.mediaVersions;
    if (item.isShow || versions == null || versions.isEmpty) {
      choices.add((item: item, index: 0));
    } else {
      for (final (index, _) in versions.indexed) {
        choices.add((item: item, index: index));
      }
    }
  }
  int height(TitleCopyChoice choice) {
    final versions = choice.item.mediaVersions;
    return versions == null || versions.isEmpty ? 0 : versions[choice.index].resolutionHeight ?? 0;
  }

  choices.sort((a, b) {
    final quality = height(b).compareTo(height(a));
    if (quality != 0) return quality;
    final byCopy = compareLibraryCopies(a.item, b.item);
    return byCopy != 0 ? byCopy : a.index.compareTo(b.index);
  });
  return choices;
}

/// The native detail layout uses the same strip for library and catalog routes.
class TitleCopyStrip extends StatelessWidget {
  const TitleCopyStrip({
    super.key,
    required this.choices,
    required this.onPlay,
    required this.onShow,
    required this.selectedKey,
    this.actionBarKey,
    this.onUp,
    this.onDown,
    this.onExplore,
    this.availability,
  });

  static double height(BuildContext context) => 20 + MediaQuery.textScalerOf(context).scale(14) * 3;
  final List<TitleCopyChoice> choices;
  final String selectedKey;
  final GlobalKey<FocusableActionBarState>? actionBarKey;
  final void Function(MediaItem, int) onPlay;
  final ValueChanged<MediaItem> onShow;
  final VoidCallback? onUp;
  final VoidCallback? onDown;
  final VoidCallback? onExplore;
  final String? availability;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    FocusableAction tile(String id, String title, String? detail, IconData icon, VoidCallback? press) {
      return FocusableAction(
        debugLabel: id,
        onPressed: press,
        builder: (context, state) => Builder(
          builder: (tileContext) {
            // D-pad traversal requests the bar's node directly. Scroll just
            // this row so choosing an offscreen copy keeps the hero in place.
            final node = Focus.of(tileContext);
            if (node.hasFocus) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (!tileContext.mounted || !node.hasFocus) return;
                final box = tileContext.findRenderObject();
                if (box == null || !box.attached) return;
                Scrollable.maybeOf(
                  tileContext,
                  axis: Axis.horizontal,
                )?.position.ensureVisible(box, alignment: .5, duration: const Duration(milliseconds: 140));
              });
            }
            return Tooltip(
              message: [title, ?detail].join(' · '),
              child: FilledButton.tonalIcon(
                key: ValueKey(id),
                onPressed: press,
                style: FilledButton.styleFrom(
                  backgroundColor: state.showFocus ? colors.inverseSurface : null,
                  foregroundColor: state.showFocus ? colors.onInverseSurface : null,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                icon: Icon(icon, size: 20),
                label: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 230),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
                      if (detail != null)
                        Text(
                          detail,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      );
    }

    final actions = <FocusableAction>[];
    for (final choice in choices) {
      final item = choice.item;
      final location = copyLocation(context, item);
      final id = 'detail-copy-${item.globalKey}#${choice.index}';
      if (item.isShow) {
        final selected = item.globalKey == selectedKey;
        actions.add(
          tile(
            id,
            copyServerName(context, item) ?? t.downloads.syncRuleUnknownServer,
            item.libraryTitle,
            selected ? Symbols.check_rounded : Symbols.tv_rounded,
            selected ? null : () => onShow(item),
          ),
        );
      } else {
        final quality = buildMediaQualityLabels(item, versionIndex: choice.index);
        final verb = item.hasActiveProgress ? t.common.resume : t.common.play;
        actions.add(
          tile(
            id,
            [verb, ...quality].join(' · '),
            location,
            Symbols.play_arrow_rounded,
            () => onPlay(item, choice.index),
          ),
        );
      }
    }
    if (onExplore != null) {
      actions.add(tile('detail-explore', t.navigation.explore, availability, Symbols.explore_rounded, onExplore));
    }
    return SizedBox(
      height: height(context),
      child: HorizontalScrollWithArrows(
        builder: (scroll) => SingleChildScrollView(
          controller: scroll,
          scrollDirection: Axis.horizontal,
          child: FocusableActionBar(
            key: actionBarKey,
            actions: actions,
            spacing: 8,
            onNavigateUp: onUp,
            onNavigateDown: onDown,
          ),
        ),
      ),
    );
  }
}
