import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../i18n/app_locale_utils.dart';
import '../../../../i18n/strings.g.dart';
import '../../../../screens/settings/accessibility_settings_screen.dart';
import '../../../../services/settings_service.dart';
import '../../../core/prefs/ng_prefs.dart';
import '../../kit/ng_rows.dart';
import '../ng_settings.dart';
import '../ng_settings_rows.dart';

/// Default / Large / Larger on the 0.1 grid of Keith's text size slider.
const _textScales = <double>[1, 1.2, 1.4];

/// Language and accessibility (set-14).
class NgSetLanguage extends StatelessWidget {
  const NgSetLanguage({super.key});

  @override
  Widget build(BuildContext context) {
    final p = t.ng.s3.set.language;
    return NgSettingsPage(
      title: p.title,
      children: [
        NgPrefChoice(
          pref: SettingsService.appLocale,
          label: p.appLanguage,
          options: [for (final locale in AppLocale.values) (locale, locale.nativeName)],
        ),
        _TextSizeRow(label: p.textSize),
        _ReduceMotionSwitch(label: p.reduceMotion, caption: p.reduceMotionHint),
        NgPrefSwitch(pref: NgPrefs.reduceTransparencyPref, label: p.reduceTransparency),
        NgPrefSwitch(pref: NgPrefs.strongFocusPref, label: p.strongFocus),
        NgPrefSegmented<NgClockFormat>(
          pref: NgPrefs.clockPref,
          label: p.clock,
          options: [
            (NgClockFormat.system, p.clockSystem),
            (NgClockFormat.h12, p.clock12),
            (NgClockFormat.h24, p.clock24),
          ],
        ),
        NgPageRow(label: p.advanced, page: (_) => const AccessibilitySettingsScreen()),
      ],
    );
  }
}

/// "Text size": accessibilityTextScale as three steps; a scale set on Keith's slider shows as the nearest step.
class _TextSizeRow extends StatelessWidget {
  const _TextSizeRow({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<double>(
    valueListenable: SettingsService.instance.listenable(SettingsService.accessibilityTextScale),
    builder: (context, scale, _) {
      final p = t.ng.s3.set.language;
      return NgSegmentedRow(
        label: label,
        options: [p.textSizeDefault, p.textSizeLarge, p.textSizeLarger],
        index: scale < 1.1
            ? 0
            : scale < 1.3
            ? 1
            : 2,
        onChanged: (i) => unawaited(ngWritePref(context, SettingsService.accessibilityTextScale, _textScales[i])),
      );
    },
  );
}

/// "Reduce motion" with the board's second line; NgPrefSwitch has no caption.
class _ReduceMotionSwitch extends StatelessWidget {
  const _ReduceMotionSwitch({required this.label, required this.caption});

  final String label;
  final String caption;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<bool>(
    valueListenable: SettingsService.instance.listenable(SettingsService.reduceMotion),
    builder: (context, value, _) => NgSwitchRow(
      label: label,
      caption: caption,
      value: value,
      onChanged: (on) => unawaited(ngWritePref(context, SettingsService.reduceMotion, on)),
    ),
  );
}
