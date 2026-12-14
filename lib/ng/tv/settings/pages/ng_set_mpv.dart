import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../i18n/strings.g.dart';
import '../../../../navigation/ui_hooks.dart';
import '../../kit/ng_dialogs.dart';
import '../../kit/ng_headers.dart';
import '../../kit/ng_kit_theme.dart';
import '../../kit/ng_overlays.dart';
import '../../kit/ng_rows.dart';
import '../ng_settings.dart';
import '../ng_settings_rows.dart';

/// The mpv.conf editor (set-30): the preset, then one row per line of the file with a check (a line that starts
/// with # is off: OK comments it out or back in), Right for edit / move / delete, and Add a line. Blank lines
/// are kept in the file but not drawn.
class NgSetMpv extends StatelessWidget {
  const NgSetMpv({super.key, required this.config});

  final TvMpvConfig config;

  List<String> get _lines => config.text.split('\n');

  /// The rows: indexes of the non-blank lines of the file.
  List<int> get _rows {
    final lines = _lines;
    return [
      for (var i = 0; i < lines.length; i++)
        if (lines[i].trim().isNotEmpty) i,
    ];
  }

  void _write(List<String> lines) => config.onChanged(lines.join('\n'));

  static bool _isOn(String line) => !line.trimLeft().startsWith('#');

  static String _toggled(String line) {
    final text = line.trimLeft();
    if (!text.startsWith('#')) return '# $text';
    return text.replaceFirst(RegExp(r'^#+\s?'), '');
  }

  Future<void> _edit(BuildContext context, int index) async {
    final lines = _lines;
    final text = await showNgInputDialog(
      context,
      title: t.common.edit,
      initial: lines[index],
      placeholder: t.mpvConfig.lineHint,
      required: false,
    );
    if (text == null) return;
    lines[index] = text.trim();
    _write(lines);
  }

  Future<void> _add(BuildContext context) async {
    final text = await showNgInputDialog(context, title: t.mpvConfig.addLine, placeholder: t.mpvConfig.lineHint);
    if (text == null || text.trim().isEmpty) return;
    final lines = _lines;
    // The document ends on its last line; a trailing blank line is kept after the new one.
    final last = lines.lastIndexWhere((l) => l.trim().isNotEmpty);
    lines.insert(last + 1, text.trim());
    _write(lines);
  }

  Future<void> _menu(BuildContext context, int index) async {
    final rows = _rows;
    final at = rows.indexOf(index);
    final options = <(String, String)>[
      ('edit', t.common.edit),
      if (at > 0) ('up', t.ng.s3c.mpv.moveUp),
      if (at < rows.length - 1) ('down', t.ng.s3c.mpv.moveDown),
      ('delete', t.mpvConfig.removeLine),
    ];
    final pick = await showNgChoiceDialog<String>(
      context,
      title: _lines[index].trim(),
      options: [for (final o in options) (o.$1, o.$2)],
    );
    if (pick == null || !context.mounted) return;
    final lines = _lines;
    switch (pick) {
      case 'edit':
        await _edit(context, index);
      case 'up':
        final other = rows[at - 1];
        final moved = lines[index];
        lines[index] = lines[other];
        lines[other] = moved;
        _write(lines);
      case 'down':
        final other = rows[at + 1];
        final moved = lines[index];
        lines[index] = lines[other];
        lines[other] = moved;
        _write(lines);
      case 'delete':
        lines.removeAt(index);
        _write(lines);
    }
  }

  Future<void> _presets(BuildContext context) async {
    final result = await showNgOverlay<_PresetPick>(
      context,
      name: 'ng-mpv-presets',
      dim: NgKit.sheetDim,
      motion: NgOverlayMotion.fromRight,
      builder: (sheet) => _PresetSheet(config: config),
    );
    if (result == null || !context.mounted) return;
    switch (result) {
      case _PresetSave():
        await config.onSavePreset();
      case _PresetLoad(:final index):
        await config.onLoadPreset(index);
      case _PresetDelete(:final index):
        final confirmed = await showNgConfirm(
          context,
          title: t.mpvConfig.deletePreset,
          body: t.mpvConfig.confirmDeletePreset,
          confirmLabel: t.mpvConfig.deletePreset,
          keepLabel: t.common.cancel,
          destructive: true,
        );
        if (confirmed) await config.onDeletePreset(index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lines = _lines;
    final rows = _rows;
    final current = config.presets.indexWhere((p) => p.text == config.text);
    return NgSettingsPage(
      title: t.screens.mpvConfig,
      footer: NgKeyHints([(t.ng.s3.kit.keyOk, t.ng.s3c.mpv.hintOk), (t.ng.s3c.mpv.keyRight, t.ng.s3c.mpv.hintRight)]),
      children: [
        NgPageRow(
          label: t.ng.s3c.mpv.preset,
          value: current >= 0 ? config.presets[current].name : t.ng.s3c.mpv.custom,
          chevron: true,
          onPressed: () => unawaited(_presets(context)),
        ),
        NgSettingsLabel(t.ng.s3c.mpv.yourLines(n: rows.length)),
        for (final i in rows)
          NgRow(
            key: ValueKey('mpv-line-$i-${lines[i]}'),
            label: lines[i].trim(),
            small: true,
            end: NgRowEnd.checkbox(_isOn(lines[i])),
            onPressed: () {
              final next = _lines;
              next[i] = _toggled(next[i]);
              _write(next);
            },
            onMenu: () => unawaited(_menu(context, i)),
          ),
        NgRow(
          label: t.mpvConfig.addLine,
          small: true,
          end: NgRowEnd.chevron(),
          onPressed: () => unawaited(_add(context)),
        ),
      ],
    );
  }
}

sealed class _PresetPick {}

class _PresetSave extends _PresetPick {}

class _PresetLoad extends _PresetPick {
  _PresetLoad(this.index);

  final int index;
}

class _PresetDelete extends _PresetPick {
  _PresetDelete(this.index);

  final int index;
}

/// The presets: Save as preset, then every saved one (OK loads it, Right deletes it).
class _PresetSheet extends StatelessWidget {
  const _PresetSheet({required this.config});

  final TvMpvConfig config;

  @override
  Widget build(BuildContext context) => NgSheetFrame(
    title: t.mpvConfig.presets,
    width: 380,
    hints: [(t.ng.s3.kit.keyBack, t.ng.s3.kit.closes), (t.ng.s3c.mpv.keyRight, t.mpvConfig.deletePreset.toLowerCase())],
    child: NgSheetList(
      children: [
        NgRow(
          label: t.mpvConfig.saveAsPreset,
          small: true,
          autofocus: true,
          enabled: config.text.trim().isNotEmpty,
          onPressed: () => Navigator.of(context).pop(_PresetSave()),
        ),
        if (config.presets.isEmpty)
          NgRow(label: t.mpvConfig.noPresets, small: true, enabled: false, onPressed: () {})
        else
          for (final (i, p) in config.presets.indexed)
            NgRow(
              label: p.name,
              small: true,
              onPressed: () => Navigator.of(context).pop(_PresetLoad(i)),
              onMenu: () => Navigator.of(context).pop(_PresetDelete(i)),
            ),
      ],
    ),
  );
}
