import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';

import '../../../../navigation/tv_screen_hooks.dart';
import '../../kit/ng_buttons.dart' show NgSpinnerMark;
import '../../kit/ng_kit_theme.dart';
import '../../kit/ng_overlays.dart';
import '../../kit/ng_progress.dart';
import '../../kit/ng_rows.dart';
import '../../theme/ng_tokens.dart';

/// A list of checkboxes in a side panel (the pre-roll videos): ticks save as they are made, Back or Close ends it.
Future<void>? ngChecklist(BuildContext context, ValueListenable<TvChecklist> state) {
  return showNgOverlay<void>(
    context,
    name: 'ng-checklist',
    dim: NgKit.sheetDim,
    motion: NgOverlayMotion.fromRight,
    builder: (sheet) => ValueListenableBuilder<TvChecklist>(
      valueListenable: state,
      builder: (context, list, _) {
        final tokens = NgTokens.of(context);
        return NgSheetFrame(
          title: list.title,
          subtitle: list.description,
          width: 460,
          child: NgSheetList(
            children: [
              if (list.loading)
                Padding(padding: const EdgeInsets.all(16), child: NgSpinnerMark(size: 20))
              else if (list.error != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: NgStatusLine(icon: 'alert', color: NgKit.error, text: list.error!),
                )
              else if (list.emptyText != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(list.emptyText!, style: NgKit.text(14, 20, tokens.textSecondary)),
                ),
              for (final (i, item) in list.items.indexed)
                NgRow(
                  label: item.label,
                  autofocus: i == 0,
                  end: NgRowEnd.checkbox(item.checked),
                  onPressed: () => item.onChanged(!item.checked),
                ),
              NgRow(label: list.closeLabel, autofocus: list.items.isEmpty, onPressed: () => Navigator.of(sheet).pop()),
            ],
          ),
        );
      },
    ),
  );
}
