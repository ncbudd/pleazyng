import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../i18n/strings.g.dart';
import '../../../../navigation/ui_hooks.dart';
import '../../kit/ng_dialogs.dart';
import '../../kit/ng_identity.dart';
import '../../kit/ng_kit_theme.dart';
import '../../kit/ng_progress.dart';
import '../../kit/ng_rows.dart';
import '../../theme/ng_tokens.dart';
import '../ng_settings.dart';

/// Connecting a Seerr server (no board; built from the settings kit): the address and Check server, then who you
/// sign in as (Plex, Jellyfin, Emby or a local account) with the fields as rows that open the keyboard dialog; a
/// password is never drawn. A Jellyfin Quick Connect code shows its boxes and the way back.
class NgSetSeerrConnect extends StatelessWidget {
  const NgSetSeerrConnect({super.key, required this.connect});

  final TvSeerrConnect connect;

  Future<void> _edit(BuildContext context, TvSeerrField f) async {
    final text = await showNgInputDialog(
      context,
      title: f.label,
      initial: f.obscure ? '' : f.value,
      placeholder: f.label,
      obscure: f.obscure,
      required: false,
    );
    if (text != null) f.onChanged(f.obscure ? text : text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final c = connect;
    final qc = c.quickConnect;
    if (qc != null) {
      return NgSettingsPage(
        title: c.title,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
            child: Text(
              t.auth.quickConnectInstructions,
              style: NgKit.text(14, 20, tokens.textSecondary, weight: FontWeight.w500),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: NgCodeBoxes(code: qc.code, boxSize: const Size(44, 60), gap: 6, fontSize: 34),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            child: c.error != null
                ? NgStatusLine(icon: 'alert', color: NgKit.error, text: c.error!)
                : NgBusyLine(
                    text: t.ng.s3.onb.waitingApprove,
                    size: 16,
                    gap: 8,
                    style: NgKit.text(14, 20, tokens.textSecondary, weight: FontWeight.w500),
                  ),
          ),
          NgRow(label: t.ng.s3.onb.newCode, icon: 'refresh', onPressed: qc.onNewCode),
          NgRow(label: t.common.cancel, autofocus: true, onPressed: qc.onCancel),
        ],
      );
    }
    return NgSettingsPage(
      title: c.title,
      children: [
        for (final (i, row) in c.rows.indexed)
          switch (row) {
            final TvSeerrField f => NgRow(
              label: f.label,
              // A password is never drawn; the row only says whether one is set.
              caption: f.value.isEmpty ? null : (f.obscure ? '••••••••' : f.value),
              enabled: !c.busy,
              autofocus: i == 0,
              end: NgRowEnd.chevron(),
              onPressed: () => unawaited(_edit(context, f)),
            ),
            final TvSeerrAction a => NgRow(
              label: a.label,
              caption: a.caption,
              enabled: !c.busy,
              autofocus: i == 0,
              end: a.value != null ? NgRowEnd.value(a.value!) : (c.busy && a.primary ? NgRowEnd.spinner() : null),
              onPressed: a.onTap,
            ),
          },
        if (c.error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Text(c.error!, style: NgKit.text(13, 18, NgKit.error, weight: FontWeight.w600)),
          ),
      ],
    );
  }
}
