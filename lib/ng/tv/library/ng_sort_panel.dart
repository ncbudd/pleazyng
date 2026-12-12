import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_sort.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';

/// The Sort by panel of a library or a hub grid (dlg-05, the Sort by block), drawn over his sort options and rules.
/// OK on a row picks it with its default direction; OK on the chosen row flips the direction; Clear drops the sort.
/// Every change is reported at once ([onChanged]); the caller applies the last one when the panel closes, as his
/// sheet did.
Future<void> showNgSortPanel(
  BuildContext context, {
  required List<MediaSort> options,
  required MediaSort? selected,
  required bool descending,
  required void Function(MediaSort sort, bool descending) onChanged,
  VoidCallback? onClear,
}) => showNgOverlay<void>(
  context,
  name: 'ng-sort-panel',
  dim: NgKit.sheetDim,
  motion: NgOverlayMotion.fromRight,
  builder: (_) =>
      NgSortPanel(options: options, selected: selected, descending: descending, onChanged: onChanged, onClear: onClear),
);

class NgSortPanel extends StatefulWidget {
  const NgSortPanel({
    super.key,
    required this.options,
    required this.selected,
    required this.descending,
    required this.onChanged,
    this.onClear,
  });

  final List<MediaSort> options;
  final MediaSort? selected;
  final bool descending;
  final void Function(MediaSort sort, bool descending) onChanged;
  final VoidCallback? onClear;

  @override
  State<NgSortPanel> createState() => _NgSortPanelState();
}

class _NgSortPanelState extends State<NgSortPanel> {
  // No sort chosen is the title sort: it carries the mark, so the current value is always shown.
  late String? _key =
      widget.selected?.key ??
      widget.options
          .where((o) => o.key.startsWith('titleSort') || o.key.toLowerCase().contains('name'))
          .firstOrNull
          ?.key;
  late bool _descending = widget.descending;

  void _pick(MediaSort sort) {
    final same = sort.key == _key;
    final next = same ? !_descending : sort.isDefaultDescending;
    setState(() {
      _key = sort.key;
      _descending = next;
    });
    widget.onChanged(sort, next);
  }

  @override
  Widget build(BuildContext context) {
    final start = widget.options.indexWhere((o) => o.key == _key);
    return NgSheetFrame(
      title: t.ng.s3c.sort.title,
      hints: [(t.ng.s3.kit.keyOk, t.ng.s3c.sort.flipHint), ...ngBackCloses()],
      child: NgSheetList(
        children: [
          for (var i = 0; i < widget.options.length; i++)
            NgChoiceRow(
              key: ValueKey('ng-sort-${widget.options[i].key}'),
              label: widget.options[i].title,
              caption: widget.options[i].key == _key
                  ? (_descending ? t.ng.s3c.sort.descending : t.ng.s3c.sort.ascending)
                  : null,
              chosen: widget.options[i].key == _key,
              radio: true,
              small: false,
              autofocus: i == (start < 0 ? 0 : start),
              onPressed: () => _pick(widget.options[i]),
            ),
          if (widget.onClear != null)
            NgRow(
              key: const ValueKey('ng-sort-clear'),
              label: t.common.clear,
              icon: 'x',
              onPressed: () {
                widget.onClear!();
                Navigator.of(context).pop();
              },
            ),
        ],
      ),
    );
  }
}
