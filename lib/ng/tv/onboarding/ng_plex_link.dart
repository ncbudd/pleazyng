import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../navigation/ui_hooks.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_identity.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_progress.dart';
import '../kit/ng_states.dart';
import '../theme/ng_tokens.dart';
import 'ng_onb_page.dart';

/// How the Plex link page shows.
enum NgPlexLinkMode { waiting, expired, offline }

/// The Plex link page (onb-02 waiting, onb-03 run out, onb-04 offline): "go to plex.tv/link", the code in four
/// 76 x 92 boxes, a status line, the pills, a divider with "or", and the QR tile on the right. Focus starts on
/// "Other ways to connect" while waiting (a stray OK never throws the code away) and on "Get a new code" once
/// the code ran out. Back is "Other ways to connect".
class NgPlexLink extends StatelessWidget {
  const NgPlexLink({
    super.key,
    required this.code,
    required this.authUrl,
    required this.onNewCode,
    required this.onOtherWays,
    this.mode = NgPlexLinkMode.waiting,
    this.message,
    this.onAddressInstead,
    this.expiresAt,
    this.onNetworkSettings,
    this.retryAt,
    this.debugFocus,
  });

  /// When the code runs out; the waiting line counts down to it.
  final DateTime? expiresAt;

  /// Offline: opens the TV's network settings.
  final VoidCallback? onNetworkSettings;

  /// Offline: when the page tries again by itself ("Trying again in 8 s").
  final DateTime? retryAt;

  final String code;
  final String authUrl;
  final VoidCallback onNewCode;
  final VoidCallback onOtherWays;
  final NgPlexLinkMode mode;

  /// The run-out or error sentence; a default when null.
  final String? message;
  final VoidCallback? onAddressInstead;

  /// Goldens: the pill drawn focused (0 first, 1 second) without real focus.
  final int? debugFocus;

  /// The page for the auth screen's Plex wait.
  static Widget fromRequest(PlexPinWaitRequest r) => NgPlexLink(
    code: r.code,
    authUrl: r.authUrl,
    onNewCode: r.onRetry,
    onOtherWays: r.onCancel,
    mode: r.error == null ? NgPlexLinkMode.waiting : (r.code.isEmpty ? NgPlexLinkMode.offline : NgPlexLinkMode.expired),
    message: r.error,
    onAddressInstead: r.onCancel,
    expiresAt: r.expiresAt,
  );

  Widget _pill(int i, String label, String? icon, VoidCallback onPressed, bool autofocus) => debugFocus != null
      ? NgPillView(label: label, icon: icon, state: debugFocus == i ? NgPartState.focus : NgPartState.rest)
      : NgPill(label: label, icon: icon, autofocus: autofocus, onPressed: onPressed);

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final s = t.ng.s3.onb;
    final hints = [(t.ng.s3.kit.keyBack, s.backOtherWays)];
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) onOtherWays();
      },
      child: mode == NgPlexLinkMode.offline ? _offline(context, hints) : _link(context, tokens, hints),
    );
  }

  Widget _offline(BuildContext context, List<(String, String)> hints) {
    final s = t.ng.s3.onb;
    return NgOnbPage(
      name: 'onb-plex-link',
      title: s.plexTitle,
      hints: hints,
      children: [
        Positioned(
          left: 48,
          top: 140,
          child: NgStateBlock(
            icon: 'wifi-off',
            kind: NgStateKind.offline,
            width: 440,
            title: s.offlineTitle,
            body: message ?? (retryAt != null ? s.offlineRetrying : s.offlineBody),
            actions: [
              _pill(0, s.tryAgain, 'refresh', onNewCode, true),
              if (onNetworkSettings != null) _pill(1, s.networkSettings, null, onNetworkSettings!, false),
              if (onAddressInstead != null) _pill(2, s.addByAddress, null, onAddressInstead!, false),
            ],
          ),
        ),
        if (retryAt != null)
          Positioned(
            left: 48,
            top: 352,
            child: _EverySecond(
              builder: (context) => NgBusyLine(
                text: s.retryingIn(seconds: _left(retryAt!).inSeconds),
                size: 14,
                gap: 7,
                style: NgKit.text(12, 16, NgTokens.of(context).textTertiary, weight: FontWeight.w500),
              ),
            ),
          ),
      ],
    );
  }

  Widget _link(BuildContext context, NgTokens tokens, List<(String, String)> hints) {
    final s = t.ng.s3.onb;
    final expired = mode == NgPlexLinkMode.expired;
    final body = NgKit.text(14, 20, tokens.textSecondary);
    return NgOnbPage(
      name: 'onb-plex-link',
      title: s.plexTitle,
      hints: hints,
      children: [
        Positioned(left: 48, top: 130, child: Text(s.goTo, style: body)),
        Positioned(
          left: 48,
          top: 150,
          child: Text(ngPlexLinkAddress, style: NgKit.text(34, 40, tokens.textPrimary, weight: FontWeight.w700)),
        ),
        Positioned(left: 48, top: 200, child: Text(s.enterCode, style: body)),
        Positioned(
          left: 48,
          top: 228,
          child: NgCodeBoxes(code: code.isEmpty ? '    ' : code, dim: expired),
        ),
        Positioned(
          left: 48,
          top: 336,
          width: 410,
          child: expired
              ? NgStatusLine(
                  icon: 'clock',
                  color: NgKit.warning,
                  text: message ?? s.codeRanOut,
                  style: NgKit.text(14, 20, tokens.textPrimary, weight: FontWeight.w600),
                )
              : _EverySecond(
                  builder: (context) => NgBusyLine(
                    text: code.isEmpty
                        ? s.gettingCode
                        : expiresAt == null
                        ? s.waitingSignIn
                        : s.waitingRunsOut(time: _mmss(_left(expiresAt!))),
                    size: 16,
                    gap: 8,
                    style: NgKit.text(14, 20, tokens.textSecondary, weight: FontWeight.w500, tabular: true),
                  ),
                ),
        ),
        Positioned(
          left: 51,
          top: 376,
          child: NgPillRow(
            inset: 0,
            children: [
              _pill(0, s.newCode, 'refresh', onNewCode, expired),
              _pill(1, s.otherWays, null, onOtherWays, !expired),
            ],
          ),
        ),
        Positioned(left: 476, top: 130, child: Container(width: 1, height: 282, color: const Color(0x1AF6EFE7))),
        Positioned(
          left: 466,
          top: 258,
          child: Container(
            width: 21,
            color: const Color(0xFF151312),
            padding: const EdgeInsets.symmetric(vertical: 4),
            alignment: Alignment.center,
            child: Text(s.or, style: NgKit.text(13, 16, tokens.textSecondary, weight: FontWeight.w500)),
          ),
        ),
        Positioned(left: 540, top: 130, child: Text(s.pointCamera, style: body)),
        Positioned(
          left: 540,
          top: 160,
          child: expired
              ? NgQrExpiredTile(label: s.runOut)
              : authUrl.isEmpty
              ? const NgSkeleton(width: 252, height: 252, radius: 12)
              : NgQrTile(data: authUrl),
        ),
      ],
    );
  }
}

Duration _left(DateTime at) {
  final left = at.difference((NgClock.debugNow ?? DateTime.now)());
  return left.isNegative ? Duration.zero : left;
}

String _mmss(Duration d) => '${d.inMinutes}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';

/// Rebuilds once a second (countdowns).
class _EverySecond extends StatefulWidget {
  const _EverySecond({required this.builder});

  final WidgetBuilder builder;

  @override
  State<_EverySecond> createState() => _EverySecondState();
}

class _EverySecondState extends State<_EverySecond> {
  late final Timer _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _timer;
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context);
}
