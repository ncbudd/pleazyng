import 'package:flutter/material.dart';

import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';

/// A group of a [showNgGroupedMenu]: a small header and its choices.
typedef NgMenuGroup<T> = (String header, List<(T value, String label)> items);

/// A panel from the right with grouped choices under small headers; OK picks and closes, Back closes.
Future<T?> showNgGroupedMenu<T>(BuildContext context, {required String title, required List<NgMenuGroup<T>> groups}) =>
    showNgOverlay<T>(
      context,
      name: 'music-more-menu',
      dim: NgKit.sheetDim,
      motion: NgOverlayMotion.fromRight,
      builder: (menuContext) {
        final children = <Widget>[];
        var first = true;
        for (final group in groups) {
          if (group.$2.isEmpty) {
            continue;
          }
          if (group.$1.isNotEmpty) {
            children.add(
              Padding(padding: EdgeInsets.fromLTRB(12, first ? 4 : 18, 12, 6), child: NgGroupLabel(group.$1)),
            );
          }
          for (final item in group.$2) {
            children.add(
              NgRow(
                key: ValueKey('menu-${item.$1}'),
                label: item.$2,
                small: true,
                autofocus: first,
                onPressed: () => Navigator.of(menuContext).pop(item.$1),
              ),
            );
            first = false;
          }
        }
        return NgSheetFrame(
          title: title,
          width: 340,
          hints: ngBackCloses(),
          child: NgSheetList(children: children),
        );
      },
    );
