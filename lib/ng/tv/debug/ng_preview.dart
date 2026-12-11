import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../../screens/auth_screen.dart';
import '../onboarding/ng_plex_link.dart';
import '../onboarding/ng_profiles.dart';

/// Debug-only build flag for emulator checks: `--dart-define=NG_PREVIEW=signin` opens the sign-in page on top of
/// the shell once it starts, without signing out (Back closes it; nothing is cleared). Empty in normal builds.
const String ngPreview = String.fromEnvironment('NG_PREVIEW');

/// Opens the preview named by [ngPreview], if any, over [context]'s root navigator.
///
/// Waits [delay] first: the profile session settles its routes after the shell's first frame.
void openNgPreview(BuildContext context, {Duration delay = const Duration(seconds: 4)}) {
  if (ngPreview.isEmpty) return;
  final navigator = Navigator.of(context, rootNavigator: true);
  unawaited(Future<void>.delayed(delay, () => _open(navigator)));
}

void _open(NavigatorState navigator) {
  if (!navigator.mounted) return;
  var which = ngPreview;
  // NG_PREVIEW=file reads the choice from /data/local/tmp/ng_preview, so one build serves every preview.
  if (which == 'file') {
    try {
      which = File('/data/local/tmp/ng_preview').readAsStringSync().trim();
    } catch (_) {
      return;
    }
  }
  switch (which) {
    case 'picker' || 'picker-many':
      // Made-up profiles (no real names), focus on a PIN-less one; OK does nothing. picker-many has two rows more.
      final names = [
        'Andrew',
        'Guest',
        'Movie night',
        'Kids',
        'Weekend',
        'Study',
        if (which == 'picker-many') ...[
          'Garage',
          'Cabin',
          'Visitors',
          'Teens',
          'Late show',
          'Holiday',
          'Archive',
          'Demo',
        ],
      ];
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => NgProfilePicker(
              serverName: 'Home server',
              initialId: 'p0',
              profiles: [
                for (var i = 0; i < names.length; i++)
                  NgProfileEntry(id: 'p$i', name: names[i], locked: i == 2, subtitle: i == 3 ? 'Kids profile' : null),
              ],
              onPick: (_) {},
              onManage: () {},
              onAdd: () {},
            ),
          ),
        ),
      );
    case 'plexlink':
      unawaited(
        navigator.push(
          MaterialPageRoute<void>(
            builder: (_) => NgPlexLink(code: 'AB12', authUrl: 'plex.tv/link', onNewCode: () {}, onOtherWays: () {}),
          ),
        ),
      );
    case 'signin':
      unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const AuthScreen())));
  }
}
