import 'package:flutter/material.dart';

import '../../../widgets/app_menu.dart';
import 'ng_headers.dart';
import 'ng_kit_theme.dart';
import 'ng_overlays.dart';
import 'ng_rows.dart';

/// His anchored pop-up menu (`showAppMenu`) as one NG right-hand panel: a header becomes a small section line, an
/// item a row (the selected one has the current fill and check), a divider a gap. OK answers with the item's value;
/// Back closes with null. His entries stay the source of truth.
Future<T?>? ngAppMenu<T>(BuildContext context, List<AppMenuEntry<T>> entries, {String? title}) => showNgOverlay<T>(
  context,
  name: 'ng-app-menu',
  dim: NgKit.sheetDim,
  motion: NgOverlayMotion.fromRight,
  builder: (_) => NgAppMenu<T>(entries: entries, title: title),
);

String? _textOf(Widget? child) {
  if (child is Text) return child.data ?? child.textSpan?.toPlainText();
  return null;
}

class NgAppMenu<T> extends StatelessWidget {
  const NgAppMenu({super.key, required this.entries, this.title});

  final List<AppMenuEntry<T>> entries;
  final String? title;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    var focused = false;
    final anySelected = entries.whereType<AppMenuItem<T>>().any((e) => e.selected && e.enabled);
    String? heading;
    for (final entry in entries) {
      if (entry is AppMenuHeader<T>) {
        heading ??= entry.label ?? _textOf(entry.child);
      } else if (entry is AppMenuItem<T>) {
        final label = entry.label ?? _textOf(entry.child) ?? entry.semanticLabel ?? '';
        final caption = entry.subtitle;
        final autofocus = !focused && entry.enabled && (entry.selected || !anySelected);
        if (autofocus) focused = true;
        rows.add(
          NgChoiceRow(
            key: ValueKey('ng-app-menu-$label'),
            label: label,
            caption: caption,
            chosen: entry.selected,
            enabled: entry.enabled,
            autofocus: autofocus,
            onPressed: () => Navigator.of(context).pop(entry.value),
          ),
        );
      } else if (entry is AppMenuDivider<T> && rows.isNotEmpty) {
        rows.add(const SizedBox(height: 8));
      }
    }
    return NgSheetFrame(
      title: title ?? heading ?? '',
      hints: ngBackCloses(),
      child: NgSheetList(children: rows),
    );
  }
}
