import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../navigation/tv_screen_hooks.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';
import '../requests/ng_requests.dart';

/// His sheets that answer with a value, as the NG right-hand panel: [builder]'s widget in a root-navigator overlay that
/// completes with whatever it pops.
Future<T?>? ngPresentResult<T>(BuildContext context, WidgetBuilder builder) => showNgOverlay<T>(
  context,
  name: 'ng-sheet',
  dim: NgKit.sheetDim,
  motion: NgOverlayMotion.fromRight,
  builder: builder,
);

Widget? ngRecordOptions(BuildContext context, TvRecordOptionsModel model) => NgRecordOptions(model: model);

/// The DVR record options: the template entries to pick from, the "Save to" row, one row per setting (switch, choice,
/// number or text through the NG pickers), and Record or Save. His state keeps every value, so each change goes back
/// to him and the panel is rebuilt from his new model.
class NgRecordOptions extends StatelessWidget {
  const NgRecordOptions({super.key, required this.model});

  final TvRecordOptionsModel model;

  Future<void> _edit(BuildContext context, TvRecordSetting s) async {
    final numeric = s.kind == 'number';
    final hook = ngTextInput(
      context,
      TvTextInputRequest(title: s.label, label: s.label, hint: s.summary, initial: s.value, allowEmpty: true),
    );
    final text = await hook;
    if (text == null) return;
    if (numeric) {
      final clean = text.trim();
      s.onChanged(clean.isEmpty ? null : int.tryParse(clean));
    } else {
      s.onChanged(text);
    }
  }

  Future<void> _choose(BuildContext context, TvRecordSetting s) async {
    final index = await ngChoice(
      context,
      TvChoiceRequest(
        title: s.label,
        labels: [for (final c in s.choices) c.$2],
        current: s.choices.indexWhere((c) => c.$1 == s.chosen),
      ),
    );
    if (index != null && index >= 0 && index < s.choices.length) s.onChanged(s.choices[index].$1);
  }

  Widget _row(BuildContext context, TvRecordSetting s, int i) {
    final key = ValueKey('ng-record-${s.id}');
    return switch (s.kind) {
      'toggle' => NgSwitchRow(
        key: key,
        label: s.label,
        caption: s.summary,
        value: s.on,
        autofocus: i == 0,
        onChanged: (v) => s.onChanged(v),
      ),
      'choice' => NgRow(
        key: key,
        label: s.label,
        caption: s.summary,
        autofocus: i == 0,
        end: NgRowEnd.value(s.value),
        onPressed: () => unawaited(_choose(context, s)),
      ),
      _ => NgRow(
        key: key,
        label: s.label,
        caption: s.summary,
        autofocus: i == 0,
        end: NgRowEnd.value(s.value.isEmpty ? '-' : s.value),
        onPressed: () => unawaited(_edit(context, s)),
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final m = model;
    final rows = <Widget>[
      if (m.entryLabels.length > 1)
        for (var i = 0; i < m.entryLabels.length; i++)
          NgChoiceRow(
            key: ValueKey('ng-record-entry-$i'),
            label: m.entryLabels[i],
            chosen: i == m.entryIndex,
            onPressed: () => m.onEntry(i),
          ),
      if (m.targetLabel.isNotEmpty)
        NgRow(
          key: const ValueKey('ng-record-target'),
          label: t.liveTv.saveTo,
          end: NgRowEnd.value(m.targetLabel, chevron: m.onTarget != null),
          onPressed: m.onTarget,
        ),
      for (var i = 0; i < m.settings.length; i++) _row(context, m.settings[i], m.entryLabels.length > 1 ? 1 : i),
      if (m.settings.isEmpty && m.emptyNote.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
          child: Text(m.emptyNote, style: NgKit.text(13, 18, const Color(0x99F5F7FA))),
        ),
      NgRow(
        key: const ValueKey('ng-record-save'),
        label: m.saveLabel,
        icon: 'check',
        autofocus: m.settings.isEmpty && m.entryLabels.length <= 1,
        enabled: !m.saving,
        end: m.saving ? NgRowEnd.spinner() : null,
        onPressed: m.onSave,
      ),
    ];
    return NgSheetFrame(
      title: m.title,
      subtitle: m.subtitle,
      hints: ngBackCloses(),
      child: NgSheetList(children: rows),
    );
  }
}
