import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../i18n/strings.g.dart';
import '../../../../screens/settings/keyboard_shortcuts_screen.dart';
import '../../../../services/keyboard_shortcuts_service.dart';
import '../../../../utils/snackbar_helper.dart';
import '../../kit/ng_dialogs.dart';
import '../ng_settings.dart';
import '../ng_settings_rows.dart';

/// Remote and buttons (set-15).
class NgSetRemote extends StatelessWidget {
  const NgSetRemote({super.key});

  Future<void> _openKeyMap(BuildContext context) async {
    final service = await KeyboardShortcutsService.getInstance();
    if (!context.mounted) return;
    await ngOpenSettingsPage(
      context,
      (_) => KeyboardShortcutsScreen(keyboardService: service, title: t.ng.s3.set.remote.changeButton),
    );
  }

  Future<void> _resetButtons(BuildContext context) async {
    final confirmed = await showNgConfirm(
      context,
      title: t.ng.s3.set.remote.putButtonsBack,
      body: t.settings.resetShortcutsConfirm,
      confirmLabel: t.common.reset,
      keepLabel: t.common.cancel,
      destructive: true,
    );
    if (!confirmed || !context.mounted) return;
    final service = await KeyboardShortcutsService.getInstance();
    await service.resetToDefaults();
    if (context.mounted) showSuccessSnackBar(context, t.settings.shortcutsReset);
  }

  @override
  Widget build(BuildContext context) {
    final r = t.ng.s3.set.remote;
    return NgSettingsPage(
      title: r.title,
      children: [
        NgPageRow(label: r.changeButton, chevron: true, onPressed: () => unawaited(_openKeyMap(context))),
        NgPageRow(label: r.putButtonsBack, onPressed: () => unawaited(_resetButtons(context))),
      ],
    );
  }
}
