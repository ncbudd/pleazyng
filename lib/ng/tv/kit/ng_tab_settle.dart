import 'dart:async';

import 'package:flutter/foundation.dart';

/// How long a tab must hold focus before its page is shown (Nick 12-12, usability a58): every NG tab bar follows
/// focus with this one pause, so passing over tabs on the way somewhere never loads each of them.
const Duration ngTabSettle = Duration(milliseconds: 250);

/// The pause itself for tab bars that build their own tabs: [focused] is called when a tab gains focus; [select]
/// runs once the tab has kept focus for [settle] ([stillFocused] says so), and never if focus moved on first.
class NgTabSettle {
  NgTabSettle({this.settle = ngTabSettle});

  final Duration settle;
  Timer? _timer;

  void focused({required bool Function() stillFocused, required VoidCallback select}) {
    _timer?.cancel();
    _timer = Timer(settle, () {
      _timer = null;
      if (stillFocused()) select();
    });
  }

  /// A key that acts at once (OK) takes over from a pending pause.
  void cancel() {
    _timer?.cancel();
    _timer = null;
  }

  void dispose() => cancel();
}
