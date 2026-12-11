import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../i18n/presentation_formats.dart';
import '../../../../i18n/strings.g.dart';
import '../../../../navigation/tv_screen_hooks.dart';
import '../../kit/ng_buttons.dart';
import '../../kit/ng_dialogs.dart';
import '../../kit/ng_glyph.dart';
import '../../kit/ng_kit_theme.dart';
import '../../kit/ng_pressable.dart';
import '../../kit/ng_rows.dart';
import '../../theme/ng_tokens.dart';
import '../ng_settings.dart';
import '../ng_settings_rows.dart';

/// Make your own (set-12): Start from, the six colours as rows with a swatch (OK picks the one to edit), then
/// the picked colour's hue, saturation, brightness and opacity as steppers, its hex value, colours from the other
/// themes and any contrast warnings; under them Keith's preview and the Save, Reset and Cancel pills. Keith's
/// screen keeps the draft, the colour maths and the save; this paints them.
Widget? ngThemeEditor(BuildContext context, TvSettingsThemeEditorRequest r) {
  if (NgSettingsScope.maybeOf(context) == null) return null;
  return _ThemeEditor(request: r);
}

class _ThemeEditor extends StatefulWidget {
  const _ThemeEditor({required this.request});

  final TvSettingsThemeEditorRequest request;

  @override
  State<_ThemeEditor> createState() => _ThemeEditorState();
}

class _ThemeEditorState extends State<_ThemeEditor> {
  final FocusNode _save = FocusNode(debugLabel: 'theme editor: save');

  TvSettingsThemeEditorRequest get request => widget.request;

  @override
  void dispose() {
    _save.dispose();
    super.dispose();
  }

  Future<void> _typeHex(BuildContext context) async {
    final text = await showNgInputDialog(
      context,
      title: t.accessibility.hexColor,
      initial: request.hex,
      placeholder: '#RRGGBB',
      shortcuts: const ['#'],
    );
    if (text != null) request.onHex(text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final r = request;
    final a = t.accessibility;
    Widget stepper(String label, String channel, double value, {required double max, required int steps}) {
      final unit = max / steps;
      return NgStepperRow(
        label: label,
        index: (value / unit).round().clamp(0, steps),
        count: steps + 1,
        valueLabel: (i) =>
            channel == 'hue' ? '${formatDecimal(i * unit, maximumDecimals: 0)}°' : formatPercent(i * unit),
        onChanged: (i) => r.onChannel(channel, (i * unit).clamp(0.0, max)),
      );
    }

    return NgSettingsPage(
      title: t.themeEditor.title,
      children: [
        NgPageRow(label: t.themeEditor.startFrom, chevron: true, onPressed: r.onStartFrom),
        NgSettingsLabel(t.themeEditor.colors),
        for (final slot in r.slots)
          NgRow(
            label: slot.label,
            current: slot.selected,
            end: NgRowEnd.custom(
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (slot.warning) ...[
                    const NgGlyph('alert', size: 14, color: NgKit.warning),
                    const SizedBox(width: 10),
                  ],
                  Text(
                    slot.hex,
                    style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500, tabular: true),
                  ),
                  const SizedBox(width: 10),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: slot.color,
                      borderRadius: BorderRadius.circular(7),
                      border: Border.all(color: NgKit.swatchLine),
                    ),
                    child: const SizedBox(width: 48, height: 22),
                  ),
                ],
              ),
            ),
            onPressed: () => r.onSelect(slot.id),
          ),
        NgSettingsLabel(r.selectedLabel),
        stepper(a.hue, 'hue', r.hue, max: 360, steps: 72),
        stepper(a.saturation, 'saturation', r.saturation, max: 1, steps: 20),
        stepper(a.brightness, 'value', r.value, max: 1, steps: 20),
        stepper(t.themeEditor.opacity, 'alpha', r.alpha, max: 1, steps: 20),
        if (r.swatches.isEmpty)
          NgDownTo(
            target: _save,
            child: NgPageRow(
              label: a.hexColor,
              value: r.hex,
              chevron: true,
              onPressed: () => unawaited(_typeHex(context)),
            ),
          )
        else
          NgPageRow(label: a.hexColor, value: r.hex, chevron: true, onPressed: () => unawaited(_typeHex(context))),
        if (r.swatches.isNotEmpty) ...[
          NgSettingsLabel(t.themeEditor.fromOtherThemes),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
            child: NgDownTo(
              target: _save,
              child: Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [for (final swatch in r.swatches) _Swatch(swatch: swatch)],
              ),
            ),
          ),
        ],
        for (final warning in r.warnings)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const NgGlyph('alert', size: 14, color: NgKit.warning),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(warning, style: NgKit.text(12, 16, tokens.textSecondary, weight: FontWeight.w500)),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 14, 0, 6),
          child: NgPillRow(
            inset: 12,
            children: [
              NgPill(
                focusNode: _save,
                label: t.common.save,
                icon: 'check',
                enabled: r.onSave != null,
                onPressed: r.onSave,
              ),
              NgPill(label: t.common.reset, enabled: r.onReset != null, onPressed: r.onReset),
              NgPill(label: t.common.cancel, onPressed: r.onCancel),
            ],
          ),
        ),
        NgSettingsLabel(t.themeEditor.preview),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
          child: ClipRRect(borderRadius: BorderRadius.circular(14), child: r.preview),
        ),
      ],
    );
  }
}

class _Swatch extends StatelessWidget {
  const _Swatch({required this.swatch});

  final TvSettingsThemeSwatch swatch;

  @override
  Widget build(BuildContext context) => NgPressable(
    onPressed: swatch.onPressed,
    semanticLabel: swatch.label,
    builder: (context, state) => DecoratedBox(
      decoration: BoxDecoration(
        color: swatch.color,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: state.ringed
              ? NgTokens.of(context).accent
              : swatch.selected
              ? NgTokens.of(context).textPrimary
              : NgKit.swatchLine,
          width: state.ringed || swatch.selected ? 2.5 : 1,
        ),
      ),
      child: const SizedBox(width: 44, height: 32),
    ),
  );
}
