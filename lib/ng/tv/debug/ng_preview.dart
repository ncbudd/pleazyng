import 'dart:async';

import 'package:flutter/material.dart';

import '../../../screens/auth_screen.dart';
import 'ng_player_preview.dart';
import 'ng_prompts_preview.dart';

/// Debug-only build flag for emulator checks: `--dart-define=NG_PREVIEW=signin` opens the sign-in page on top of
/// the shell once it starts, without signing out (Back closes it; nothing is cleared). `NG_PREVIEW=player` opens
/// the TV player controls over a dark frame with a made-up episode (no server, no playback: every button only
/// logs what it would do). `NG_PREVIEW=prompts` opens the Still watching card, the missing-episode dialog and the
/// pre-play track dialog, each from a pill, with made-up data. Empty in normal builds.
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
  switch (ngPreview) {
    case 'signin':
      unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const AuthScreen())));
    case 'player':
      unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const NgPlayerPreview())));
    case 'prompts':
      unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const NgPromptsPreview())));
  }
}
