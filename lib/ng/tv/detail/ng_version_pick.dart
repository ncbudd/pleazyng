import 'package:flutter/material.dart';

import '../../../utils/media_copy_label.dart';
import '../../../i18n/strings.g.dart';
import '../../core/detail/ng_versions.dart';
import '../kit/ng_kit_theme.dart';
import 'ng_detail_parts.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';

/// One way to play a multi-copy title in the "Version & Quality" picker: a copy's version, named as the compare
/// sheet names it ("4K Dolby Vision", caption "Atmos 7.1 . 38 GB").
class NgVersionPick {
  const NgVersionPick({required this.option, required this.label, this.caption, this.selected = false});

  final NgVersionOption option;
  final String label;
  final String? caption;
  final bool selected;
}

/// The version step of More > Version & Quality for a title with several copies or versions (his
/// `promptAndPlayVersion` only sees the versions of the one server item; the page's copies are separate items).
/// Completes with the picked option, null when closed. The quality step follows in his flow.
Future<NgVersionOption?> showNgVersionPicker(BuildContext context, {required List<NgVersionPick> picks}) =>
    showNgOverlay<NgVersionOption>(
      context,
      name: 'ng-version-pick',
      dim: NgKit.sheetDim,
      motion: NgOverlayMotion.fromRight,
      builder: (_) => NgVersionPickSheet(picks: picks),
    );

class NgVersionPickSheet extends StatelessWidget {
  const NgVersionPickSheet({super.key, required this.picks});

  final List<NgVersionPick> picks;

  @override
  Widget build(BuildContext context) {
    final start = picks.indexWhere((p) => p.selected);
    return NgSheetFrame(
      title: t.videoControls.versionQualityButton,
      width: 400,
      child: NgSheetList(
        children: [
          for (var i = 0; i < picks.length; i++)
            NgChoiceRow(
              key: ValueKey('ng-version-pick-$i'),
              label: picks[i].label,
              caption: picks[i].caption,
              chosen: picks[i].selected,
              small: false,
              autofocus: i == (start < 0 ? 0 : start),
              onPressed: () => Navigator.of(context).pop(picks[i].option),
            ),
        ],
      ),
    );
  }
}

/// The picker's rows for [options] (best first, as the Play tiles): each copy by resolution and edition with its
/// range and sound as the caption; [start] (what Play starts) is the one focused.
List<NgVersionPick> ngVersionPicks(BuildContext context, List<NgVersionOption> options, NgVersionOption? start) {
  if (options.length < 2) return const [];
  return [
    for (final o in options)
      () {
        final l = ngTileLabels(o, single: false, resume: false, sharedResolution: true);
        final head = [?o.resolutionWord, ?o.edition].join(' ');
        return NgVersionPick(
          option: o,
          label: head.isEmpty ? l.title : [head, ?l.tag].join(' '),
          caption: [copyLocation(context, o.copy), if (l.subtitle.isNotEmpty) l.subtitle].join(' · '),
          selected: o.key == start?.key,
        );
      }(),
  ];
}
