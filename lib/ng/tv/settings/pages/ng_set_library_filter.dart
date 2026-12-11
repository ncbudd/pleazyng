import 'package:flutter/material.dart';

import '../../../../navigation/ui_hooks.dart';
import '../../kit/ng_kit_theme.dart';
import '../../kit/ng_dialogs.dart';
import '../../kit/ng_rows.dart';
import '../../theme/ng_tokens.dart';
import '../ng_settings.dart';

/// The libraries a tracker syncs (no board; built from the settings kit): the hint for the mode, the mode choice,
/// then a switch per library, grouped by server when there is more than one.
class NgSetLibraryFilter extends StatelessWidget {
  const NgSetLibraryFilter({super.key, required this.filter});

  final TvLibraryFilter filter;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final f = filter;
    return NgSettingsPage(
      title: f.title,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: Text(f.hint, style: NgKit.text(12, 16, tokens.textSecondary, weight: FontWeight.w500)),
        ),
        NgRow(
          label: f.modeLabel,
          end: NgRowEnd.value(f.modeOptions[f.modeCurrent.clamp(0, f.modeOptions.length - 1)]),
          onPressed: () async {
            final i = await showNgChoiceDialog<int>(
              context,
              title: f.modeLabel,
              options: [for (final (i, o) in f.modeOptions.indexed) (i, o)],
              current: f.modeCurrent,
            );
            if (i != null) f.onMode(i);
          },
        ),
        if (f.groups.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 14, 12, 4),
            child: Text(f.emptyText, style: NgKit.text(14, 20, tokens.textSecondary, weight: FontWeight.w500)),
          )
        else
          for (final g in f.groups) ...[
            NgSettingsLabel(g.title ?? f.librariesLabel),
            for (final item in g.items) NgSwitchRow(label: item.label, value: item.value, onChanged: item.onChanged),
          ],
      ],
    );
  }
}
