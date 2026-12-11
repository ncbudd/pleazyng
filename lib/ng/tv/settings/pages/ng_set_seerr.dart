import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../i18n/strings.g.dart';
import '../../../../models/seerr/seerr_session.dart';
import '../../../../providers/seerr_account_provider.dart';
import '../../kit/ng_dialogs.dart';
import '../../kit/ng_rows.dart';
import '../ng_settings.dart';

/// Seerr requests (set-24), connected state: who is signed in and how, the instance, and Disconnect (asks first).
/// The board's request defaults have no setting behind them in the app, so only what exists is drawn.
class NgSetSeerr extends StatelessWidget {
  const NgSetSeerr({super.key});

  Future<void> _disconnect(BuildContext context, SeerrAccountProvider account) async {
    final confirmed = await showNgConfirm(
      context,
      title: t.seerr.disconnectConfirm,
      body: t.seerr.disconnectConfirmBody,
      confirmLabel: t.common.disconnect,
      keepLabel: t.common.cancel,
      destructive: true,
    );
    if (!confirmed) return;
    await account.disconnect();
    // The page pops itself below once the provider rebuilds with no session.
  }

  @override
  Widget build(BuildContext context) {
    final account = context.watch<SeerrAccountProvider>();
    final session = account.session;
    if (session == null) {
      // The session was dropped in the background: leave, the Services row is the way to reconnect.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) Navigator.of(context).maybePop();
      });
      return NgSettingsPage(title: t.seerr.title, children: const []);
    }
    final method = switch (session.method) {
      SeerrAuthMethod.plex => 'Plex',
      SeerrAuthMethod.jellyfin => 'Jellyfin',
      SeerrAuthMethod.emby => 'Emby',
      SeerrAuthMethod.local => t.seerr.email,
      SeerrAuthMethod.quickConnect => t.auth.quickConnect,
    };
    return NgSettingsPage(
      title: t.seerr.title,
      children: [
        NgRow(
          label: session.instanceLabel.isNotEmpty ? session.instanceLabel : t.seerr.instance,
          caption: session.baseUrl,
          onPressed: () {},
        ),
        NgRow(
          label: t.services.connectedAs(username: session.displayName),
          caption: method,
          onPressed: () {},
        ),
        NgRow(label: t.common.disconnect, destructive: true, onPressed: () => unawaited(_disconnect(context, account))),
      ],
    );
  }
}
