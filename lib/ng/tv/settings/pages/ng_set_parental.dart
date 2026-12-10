import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../i18n/strings.g.dart';
import '../../../../models/parental_rating.dart';
import '../../../../profiles/profile.dart';
import '../../../../screens/profile/pin_entry_dialog.dart';
import '../../../../screens/settings/parental_controls_screen.dart' show parentalRatingLimitLabel;
import '../../../../services/parental_controls_service.dart';
import '../../../../services/settings_service.dart';
import '../../../../utils/snackbar_helper.dart';
import '../../../../widgets/settings_builder.dart';
import '../../kit/ng_dialogs.dart';
import '../../kit/ng_rows.dart';
import '../ng_settings.dart';
import '../ng_settings_rows.dart';

/// On/Off status of Parental controls for the Settings category list.
String? ngSetParentalValue() {
  final settings = SettingsService.instanceOrNull;
  if (settings == null) return null;
  return settings.read(SettingsService.parentalControlsEnabled) ? t.ng.s3.set.on : t.ng.s3.set.off;
}

/// Parental controls (set-25).
class NgSetParental extends StatelessWidget {
  const NgSetParental({super.key});

  Future<void> _enable(BuildContext context) async {
    final pin = await captureAndConfirmPin(
      context,
      onMismatch: (ctx) => showErrorSnackBar(ctx, t.profiles.pinsDontMatch),
    );
    if (pin == null || !context.mounted) return;
    final hash = await computePinHash(pin);
    if (!context.mounted) return;
    await ngWritePref(context, SettingsService.parentalControlsPinHash, hash);
    if (!context.mounted) return;
    await ngWritePref(context, SettingsService.parentalControlsEnabled, true);
    ParentalControlsService.lockNow();
    if (context.mounted) showSuccessSnackBar(context, t.parentalControls.enabledMessage);
  }

  Future<void> _disable(BuildContext context) async {
    if (!await ParentalControlsService.requestPin(context) || !context.mounted) return;
    await ngWritePref(context, SettingsService.parentalControlsEnabled, false);
    if (!context.mounted) return;
    await ngWritePref(context, SettingsService.parentalControlsPinHash, null);
    ParentalControlsService.lockNow();
    if (context.mounted) showSuccessSnackBar(context, t.parentalControls.disabledMessage);
  }

  Future<void> _selectRatingLimit(BuildContext context, ParentalRatingLimit current) async {
    if (!await ParentalControlsService.requestPin(context) || !context.mounted) return;
    final picked = await showNgChoiceDialog<ParentalRatingLimit>(
      context,
      title: t.ng.s3.set.parental.moviesUpTo,
      current: current,
      options: [for (final limit in ParentalRatingLimit.values) (limit, parentalRatingLimitLabel(limit))],
    );
    if (picked == null || !context.mounted) return;
    await ngWritePref(context, SettingsService.parentalControlsMaxRating, picked);
    ParentalControlsService.lockNow();
    if (context.mounted) showSuccessSnackBar(context, t.parentalControls.ratingChangedMessage);
  }

  Future<void> _setBlockUnrated(BuildContext context, bool value) async {
    if (!await ParentalControlsService.requestPin(context) || !context.mounted) return;
    await ngWritePref(context, SettingsService.parentalControlsBlockUnrated, value);
    ParentalControlsService.lockNow();
    if (context.mounted) showSuccessSnackBar(context, t.parentalControls.ratingChangedMessage);
  }

  Future<void> _changePin(BuildContext context) async {
    if (!await ParentalControlsService.requestPin(context) || !context.mounted) return;
    final pin = await captureAndConfirmPin(
      context,
      onMismatch: (ctx) => showErrorSnackBar(ctx, t.profiles.pinsDontMatch),
    );
    if (pin == null || !context.mounted) return;
    final hash = await computePinHash(pin);
    if (!context.mounted) return;
    await ngWritePref(context, SettingsService.parentalControlsPinHash, hash);
    ParentalControlsService.lockNow();
    if (context.mounted) showSuccessSnackBar(context, t.parentalControls.pinChangedMessage);
  }

  @override
  Widget build(BuildContext context) {
    final p = t.ng.s3.set.parental;
    return SettingsBuilder(
      prefs: [
        SettingsService.parentalControlsEnabled,
        SettingsService.parentalControlsMaxRating,
        SettingsService.parentalControlsBlockUnrated,
      ],
      builder: (context) {
        final settings = SettingsService.instance;
        final enabled = settings.read(SettingsService.parentalControlsEnabled);
        final limit = settings.read(SettingsService.parentalControlsMaxRating);
        final blockUnrated = settings.read(SettingsService.parentalControlsBlockUnrated);
        return NgSettingsPage(
          title: p.title,
          children: [
            NgPageRow(
              label: p.lockWithPin,
              value: enabled ? t.ng.s3.set.on : t.ng.s3.set.off,
              chevron: true,
              onPressed: () => unawaited(enabled ? _disable(context) : _enable(context)),
            ),
            NgPageRow(
              label: p.moviesUpTo,
              value: parentalRatingLimitLabel(limit),
              enabled: enabled,
              chevron: true,
              onPressed: () => unawaited(_selectRatingLimit(context, limit)),
            ),
            NgSwitchRow(
              label: p.hideNoRating,
              value: blockUnrated,
              enabled: enabled,
              onChanged: (next) => unawaited(_setBlockUnrated(context, next)),
            ),
            NgPageRow(
              label: p.changePin,
              enabled: enabled,
              chevron: true,
              onPressed: () => unawaited(_changePin(context)),
            ),
          ],
        );
      },
    );
  }
}
