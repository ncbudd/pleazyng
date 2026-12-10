import 'dart:async';

import 'package:flutter/material.dart';

import '../../../screens/auth_screen.dart';

/// Debug-only build flag for emulator checks: `--dart-define=NG_PREVIEW=signin` opens the sign-in page on top of
/// the shell once it starts, without signing out (Back closes it; nothing is cleared). Empty in normal builds.
const String ngPreview = String.fromEnvironment('NG_PREVIEW');

/// Opens the preview named by [ngPreview], if any, over [context]'s root navigator.
void openNgPreview(BuildContext context) {
  if (ngPreview.isEmpty) return;
  final navigator = Navigator.of(context, rootNavigator: true);
  switch (ngPreview) {
    case 'signin':
      unawaited(navigator.push(MaterialPageRoute<void>(builder: (_) => const AuthScreen(initializeServices: false))));
  }
}
