import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../services/settings_mutation_service.dart';
import '../../../services/settings_service.dart';
import '../../../utils/snackbar_helper.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_rows.dart';

/// Rows of a set-* board bound to Keith's settings: each reads a [Pref] live and writes through
/// [SettingsMutationService], so a change applies at once and runs the same side effects as Keith's tiles.

/// Saves [value] under [pref] the way Keith's tiles do; a declined effect shows its message.
Future<void> ngWritePref<T>(BuildContext context, Pref<T> pref, T value) async {
  final failure = await const SettingsMutationService().write(context, pref, value);
  if (failure != null && context.mounted) showErrorSnackBar(context, failure.display);
}

/// Sends Down from [child] to [target] (the first pill of the row under it): a wide row is nearer to the last pill
/// than the first by geometry, so the plain directional move would skip it.
class NgDownTo extends StatelessWidget {
  const NgDownTo({super.key, required this.target, required this.child});

  final FocusNode target;
  final Widget child;

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onKeyEvent: (node, event) {
      if (event.logicalKey != LogicalKeyboardKey.arrowDown || !target.canRequestFocus) return KeyEventResult.ignored;
      if (event is KeyDownEvent) target.requestFocus();
      return KeyEventResult.handled;
    },
    child: child,
  );
}

/// Opens [builder] as a sub-page of the settings page ("Parent › Page"); Back returns to the row.
Future<void> ngOpenSettingsPage(BuildContext context, WidgetBuilder builder) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: builder));

class _PrefBuilder<T> extends StatelessWidget {
  const _PrefBuilder({required this.pref, required this.builder});

  final Pref<T> pref;
  final Widget Function(BuildContext context, T value) builder;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<T>(
    valueListenable: SettingsService.instance.listenable(pref),
    builder: (context, value, _) => builder(context, value),
  );
}

/// A switch row: OK flips [pref].
class NgPrefSwitch extends StatelessWidget {
  const NgPrefSwitch({
    super.key,
    required this.pref,
    required this.label,
    this.caption,
    this.enabled = true,
    this.invert = false,
  });

  final Pref<bool> pref;
  final String label;
  final String? caption;
  final bool enabled;

  /// The row reads "on" when the setting is false (a "Disable …" setting worded as what it keeps).
  final bool invert;

  @override
  Widget build(BuildContext context) => _PrefBuilder<bool>(
    pref: pref,
    builder: (context, value) => NgSwitchRow(
      label: label,
      caption: caption,
      value: value != invert,
      enabled: enabled,
      onChanged: (on) => unawaited(ngWritePref(context, pref, on != invert)),
    ),
  );
}

/// A value row: the current choice at the right with a chevron; OK opens the choice dialog (kit 5).
class NgPrefChoice<T> extends StatelessWidget {
  const NgPrefChoice({
    super.key,
    required this.pref,
    required this.label,
    required this.options,
    this.enabled = true,
    this.caption,
    this.onChanged,
  });

  final Pref<T> pref;
  final String label;

  /// A second line under the label, only where the board has one.
  final String? caption;
  final List<(T value, String label)> options;
  final bool enabled;

  /// Runs after the choice is saved (Keith's follow-on writes).
  final FutureOr<void> Function(T value)? onChanged;

  @override
  Widget build(BuildContext context) => _PrefBuilder<T>(
    pref: pref,
    builder: (context, value) {
      final current = options.where((o) => o.$1 == value).firstOrNull;
      return NgRow(
        label: label,
        caption: caption,
        enabled: enabled,
        end: current == null ? NgRowEnd.chevron() : NgRowEnd.value(current.$2),
        onPressed: () async {
          final picked = await showNgChoiceDialog<T>(context, title: label, options: options, current: value);
          if (picked == null || picked == value || !context.mounted) return;
          await ngWritePref(context, pref, picked);
          if (onChanged != null) await onChanged!(picked);
        },
      );
    },
  );
}

/// A stepper row over [values]: OK enters adjust mode, Left/Right step, the value saves at once.
class NgPrefStepper<T> extends StatelessWidget {
  const NgPrefStepper({
    super.key,
    required this.pref,
    required this.label,
    required this.values,
    required this.format,
    this.enabled = true,
  });

  final Pref<T> pref;
  final String label;
  final List<T> values;
  final String Function(T value) format;
  final bool enabled;

  @override
  Widget build(BuildContext context) => _PrefBuilder<T>(
    pref: pref,
    builder: (context, value) {
      final at = values.indexOf(value);
      final list = at < 0 ? [...values, value] : values;
      return NgStepperRow(
        label: label,
        index: at < 0 ? list.length - 1 : at,
        count: list.length,
        enabled: enabled,
        directKeys: true,
        valueLabel: (i) => format(list[i]),
        onChanged: (i) => unawaited(ngWritePref(context, pref, list[i])),
      );
    },
  );
}

/// A slider row over [values] (sorted): OK enters adjust mode, Left/Right step, the value saves at once. A stored
/// value between the steps is kept as an extra step so it is never lost.
class NgPrefSlider extends StatelessWidget {
  const NgPrefSlider({
    super.key,
    required this.pref,
    required this.label,
    required this.values,
    required this.format,
    this.caption,
    this.enabled = true,
    this.descending = false,
  });

  final Pref<int> pref;
  final String label;
  final List<int> values;
  final String Function(int value) format;
  final String? caption;
  final bool enabled;

  /// [values] run from the largest stored number to the smallest (the slider still grows to the right).
  final bool descending;

  @override
  Widget build(BuildContext context) => _PrefBuilder<int>(
    pref: pref,
    builder: (context, value) {
      final list = values.contains(value)
          ? values
          : ([...values, value]..sort((a, b) => descending ? b.compareTo(a) : a.compareTo(b)));
      return NgSliderRow(
        label: label,
        caption: caption,
        index: list.indexOf(value),
        count: list.length,
        enabled: enabled,
        valueLabel: (i) => format(list[i]),
        onChanged: (i) => unawaited(ngWritePref(context, pref, list[i])),
      );
    },
  );
}

/// A segmented row over [options]: OK enters adjust mode, Left/Right choose.
class NgPrefSegmented<T> extends StatelessWidget {
  const NgPrefSegmented({
    super.key,
    required this.pref,
    required this.label,
    required this.options,
    this.enabled = true,
  });

  final Pref<T> pref;
  final String label;
  final List<(T value, String label)> options;
  final bool enabled;

  @override
  Widget build(BuildContext context) => _PrefBuilder<T>(
    pref: pref,
    builder: (context, value) => NgSegmentedRow(
      label: label,
      options: [for (final o in options) o.$2],
      index: options.indexWhere((o) => o.$1 == value).clamp(0, options.length - 1),
      enabled: enabled,
      onChanged: (i) => unawaited(ngWritePref(context, pref, options[i].$1)),
    ),
  );
}

/// A row that opens a sub-page ([page]) or runs [onPressed]; [value] shows at the right before the chevron.
class NgPageRow extends StatelessWidget {
  const NgPageRow({
    super.key,
    required this.label,
    this.value,
    this.caption,
    this.page,
    this.onPressed,
    this.destructive = false,
    this.external = false,
    this.chevron = false,
    this.enabled = true,
    this.captionLines = 1,
  });

  final String label;
  final String? value;

  /// A long caption wraps to this many lines instead of being cut off.
  final int captionLines;


  /// The row's second line (the board's grey line under the label).
  final String? caption;
  final WidgetBuilder? page;
  final VoidCallback? onPressed;

  /// A coral row (opens a destructive confirm).
  final bool destructive;

  /// Leaves the app (a browser, another app): the "ext" mark instead of a chevron.
  final bool external;

  /// A chevron on a row that opens something by [onPressed] (a dialog or a Keith screen pushed by hand).
  final bool chevron;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final page = this.page;
    return NgRow(
      label: label,
      caption: caption,
      captionLines: captionLines,
      destructive: destructive,
      enabled: enabled,
      end: destructive
          ? null
          : value != null
          ? NgRowEnd.value(value!, chevron: page != null || chevron, middleEllipsis: true)
          : page != null || chevron
          ? NgRowEnd.chevron()
          : null,
      onPressed: page != null ? () => unawaited(ngOpenSettingsPage(context, page)) : onPressed,
    );
  }
}
