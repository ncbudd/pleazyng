import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_progress.dart';
import '../kit/ng_rows.dart';
import '../theme/ng_tokens.dart';
import 'ng_onb_page.dart';

/// One two-line row on a full-width choice page.
@immutable
class NgListEntry {
  const NgListEntry({
    required this.icon,
    required this.label,
    this.caption,
    this.value,
    this.onPressed,
    this.warn = false,
    this.enabled = true,
  });

  final String icon;
  final String label;
  final String? caption;

  /// A value at the right (with a chevron); a bare chevron when null.
  final String? value;

  /// Null: an information row (no chevron, not focusable).
  final VoidCallback? onPressed;

  /// An amber alert before the caption.
  final bool warn;

  /// False: shown dimmed (still focusable) while the action is unavailable.
  final bool enabled;
}

/// A full-width page of two-line rows (onb-15 access gate, srv-01 add a connection): title and one line, rows x 48
/// to 568 from y 162 at [pitch]. Focus starts on the first row.
class NgRowListPage extends StatelessWidget {
  const NgRowListPage({
    super.key,
    required this.name,
    required this.title,
    required this.rows,
    required this.backHint,
    this.sub,
    this.pitch = 58,
    this.onBack,
    this.debugFocused,
  });

  final String name;
  final String title;
  final String? sub;
  final List<NgListEntry> rows;
  final String backHint;
  final double pitch;
  final VoidCallback? onBack;
  final int? debugFocused;

  @override
  Widget build(BuildContext context) {
    final page = NgOnbPage(
      name: name,
      title: title,
      sub: sub,
      hints: [(t.ng.s3.kit.keyBack, backHint)],
      children: [
        // Rows past the hint line scroll; focus moving down brings them up.
        Positioned(
          left: 48,
          top: 162,
          width: 520,
          bottom: 60,
          child: SingleChildScrollView(
            clipBehavior: Clip.none,
            child: Column(
              children: [
                for (var i = 0; i < rows.length; i++)
                  Padding(
                    padding: EdgeInsets.only(top: i == 0 ? 0 : pitch - 54),
                    child: _row(i),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
    if (onBack == null) return page;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) onBack!();
      },
      child: page,
    );
  }

  Widget _row(int i) {
    final r = rows[i];
    final end = r.value != null
        ? NgRowEnd.value(r.value!)
        : r.onPressed == null
        ? null
        : NgRowEnd.chevron();
    if (debugFocused != null || r.onPressed == null) {
      return NgRowView(
        label: r.label,
        caption: r.caption,
        icon: r.icon,
        end: end,
        width: 520,
        warn: r.warn,
        state: i == debugFocused ? NgPartState.focus : NgPartState.rest,
      );
    }
    return NgRow(
      label: r.label,
      caption: r.caption,
      icon: r.icon,
      end: end,
      width: 520,
      warn: r.warn,
      autofocus: i == rows.indexWhere((e) => e.onPressed != null),
      enabled: r.enabled,
      onPressed: r.onPressed,
    );
  }
}

/// onb-05: signed in, looking for servers. The tick line, a 44 spinner with "Finding your servers", three row
/// skeletons and Cancel (the only control). Back is Cancel.
class NgFindingServers extends StatelessWidget {
  const NgFindingServers({super.key, this.userName, required this.onCancel, this.debugFocus = false});

  /// The Plex account name; null when not known yet.
  final String? userName;
  final VoidCallback onCancel;
  final bool debugFocus;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final s = t.ng.s3.onb;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) onCancel();
      },
      child: NgOnbPage(
        name: 'onb-finding-servers',
        title: s.plexTitle,
        hints: [(t.ng.s3.kit.keyBack, s.backStops)],
        children: [
          Positioned(
            left: 48,
            top: 134,
            child: Row(
              children: [
                NgGlyph('check', size: 18, color: NgKit.done, strokeWidth: 2.4),
                const SizedBox(width: 9),
                Text(
                  userName == null ? s.signedIn : s.signedInAs(name: userName!),
                  style: NgKit.text(16, 20, tokens.textPrimary, weight: FontWeight.w600),
                ),
              ],
            ),
          ),
          Positioned(
            left: 48,
            top: 182,
            child: Row(
              children: [
                const NgSpinner(size: 44),
                const SizedBox(width: 14),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.findingServers, style: NgKit.text(20, 26, tokens.textPrimary, weight: FontWeight.w700)),
                    Text(s.findingServersLine, style: NgKit.text(14, 20, tokens.textSecondary)),
                  ],
                ),
              ],
            ),
          ),
          for (var i = 0; i < 3; i++)
            Positioned(left: 48, top: 258 + i * 58.0, child: const NgSkeleton(width: 520, height: 54, radius: 12)),
          Positioned(
            left: 51,
            top: 446,
            child: debugFocus
                ? NgPillView(label: s.cancel, state: NgPartState.focus)
                : NgPill(label: s.cancel, autofocus: true, onPressed: onCancel),
          ),
        ],
      ),
    );
  }
}

/// A library count on the server card.
typedef NgLibraryCount = ({String icon, String label, String count});

/// One server on the server picker.
@immutable
class NgServerEntry {
  const NgServerEntry({
    required this.name,
    required this.caption,
    required this.online,
    required this.onPressed,
    this.kind,
    this.libraries = const [],
    this.busy = false,
  });

  final String name;

  /// "Yours · On this network", or for a server that does not answer, when it was last seen.
  final String caption;
  final bool online;
  final VoidCallback onPressed;

  /// "Plex Media Server · on this network", on the card.
  final String? kind;
  final List<NgLibraryCount> libraries;

  /// Trying again after OK on a server that did not answer.
  final bool busy;
}

// ignore: unused-code
/// onb-06: choose a server. Server rows (x 48 to 568 from y 162, 58 apart) with a status dot and word, a hairline,
/// "Add a server by address" and "Sign in with a different account"; the card on the right follows focus and is
/// never focusable. Focus starts on the first server that answers.
class NgServerPicker extends StatefulWidget {
  const NgServerPicker({
    super.key,
    required this.userName,
    required this.servers,
    required this.onAddByAddress,
    required this.onOtherAccount,
    this.debugFocused,
  });

  final String userName;
  final List<NgServerEntry> servers;
  final VoidCallback onAddByAddress;
  final VoidCallback onOtherAccount;
  final int? debugFocused;

  @override
  State<NgServerPicker> createState() => _NgServerPickerState();
}

class _NgServerPickerState extends State<NgServerPicker> {
  late int _focused = widget.debugFocused ?? _firstOnline;

  int get _firstOnline {
    final i = widget.servers.indexWhere((s) => s.online);
    return i < 0 ? 0 : i;
  }

  Widget _status(NgTokens tokens, NgServerEntry e) {
    final s = t.ng.s3.onb;
    final color = e.online ? NgKit.done : NgKit.warning;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          e.online ? s.online : s.notAnswering,
          style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w500),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final s = t.ng.s3.onb;
    final servers = widget.servers;
    final shown = servers.isEmpty ? null : servers[_focused.clamp(0, servers.length - 1)];
    final listHeight = (servers.length * 58.0).clamp(0.0, 174.0);
    final dividerTop = 162 + listHeight + 8;
    Widget row(int i) {
      final e = servers[i];
      final end = e.busy ? NgRowEnd.spinner() : NgRowEnd.custom(_status(tokens, e));
      final caption = e.online ? e.caption : '${e.caption} · ${s.okTriesAgain}';
      if (widget.debugFocused != null) {
        return NgRowView(
          label: e.name,
          caption: caption,
          icon: 'server',
          end: end,
          width: 520,
          warn: !e.online,
          state: i == widget.debugFocused ? NgPartState.focus : NgPartState.rest,
        );
      }
      return NgRow(
        label: e.name,
        caption: caption,
        icon: 'server',
        end: end,
        width: 520,
        warn: !e.online,
        autofocus: i == _firstOnline,
        onPressed: e.onPressed,
        onFocusChange: (f) {
          if (f && _focused != i) setState(() => _focused = i);
        },
      );
    }

    Widget action(String label, String icon, VoidCallback onPressed) => widget.debugFocused != null
        ? NgRowView(label: label, icon: icon, end: NgRowEnd.chevron(), width: 520)
        : NgRow(label: label, icon: icon, end: NgRowEnd.chevron(), width: 520, onPressed: onPressed);

    return NgOnbPage(
      name: 'onb-server-picker',
      title: s.chooseServer,
      sub: s.chooseServerLine(name: widget.userName),
      hints: [(t.ng.s3.kit.keyBack, s.backOtherWays)],
      children: [
        Positioned(
          left: 48,
          top: 162,
          width: 520,
          height: listHeight,
          child: SingleChildScrollView(
            child: Column(
              children: [
                for (var i = 0; i < servers.length; i++)
                  Padding(
                    padding: EdgeInsets.only(top: i == 0 ? 0 : 4),
                    child: row(i),
                  ),
              ],
            ),
          ),
        ),
        Positioned(
          left: 48,
          top: dividerTop,
          child: Container(width: 496, height: 1, color: tokens.innerLine),
        ),
        Positioned(
          left: 48,
          top: dividerTop + 10,
          width: 520,
          child: Column(
            children: [
              action(s.addByAddress, 'plus', widget.onAddByAddress),
              const SizedBox(height: 2),
              action(s.otherAccount, 'person', widget.onOtherAccount),
            ],
          ),
        ),
        if (shown != null)
          Positioned(
            left: 600,
            top: 162,
            width: 312,
            child: NgBox(
              padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
              decoration: ShapeDecoration(
                color: NgKit.sideCard,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: tokens.innerLine),
                ),
              ),
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 150),
                child: Column(
                  key: ValueKey(shown.name),
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(shown.name, style: NgKit.text(20, 26, tokens.textPrimary, weight: FontWeight.w700)),
                    if (shown.kind != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text(
                          shown.kind!,
                          style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w500),
                        ),
                      ),
                    const SizedBox(height: 12),
                    for (final lib in shown.libraries)
                      SizedBox(
                        height: 21,
                        child: Row(
                          children: [
                            NgGlyph(lib.icon, size: 14, color: tokens.textTertiary),
                            const SizedBox(width: 8),
                            Text(lib.label, style: NgKit.text(13, 18, tokens.textBody)),
                            const Spacer(),
                            Text(lib.count, style: NgKit.text(13, 18, tokens.textTertiary, tabular: true)),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// onb-13 and onb-14: starting up and connecting. The large mark and name and a spinner line; after [slowAfter]
/// the line becomes "Still trying to reach …" with Keep waiting (focused), Switch server and Watch downloads.
class NgStarting extends StatefulWidget {
  const NgStarting({
    super.key,
    required this.serverName,
    this.status,
    this.onSwitchServer,
    this.onWatchDownloads,
    this.slowAfter = const Duration(seconds: 8),
    this.debugSlow = false,
  });

  final String serverName;

  /// Shown instead of "Connecting to …" when no server is named yet.
  final String? status;
  final VoidCallback? onSwitchServer;
  final VoidCallback? onWatchDownloads;
  final Duration slowAfter;
  final bool debugSlow;

  @override
  State<NgStarting> createState() => _NgStartingState();
}

class _NgStartingState extends State<NgStarting> {
  Timer? _timer;
  late bool _slow = widget.debugSlow;

  @override
  void initState() {
    super.initState();
    if (!_slow) _timer = Timer(widget.slowAfter, () => mounted ? setState(() => _slow = true) : null);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _keepWaiting() {
    setState(() => _slow = false);
    _timer?.cancel();
    _timer = Timer(widget.slowAfter, () => mounted ? setState(() => _slow = true) : null);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final s = t.ng.s3.onb;
    final focusPills = !widget.debugSlow;
    return NgOnbPage(
      name: 'onb-starting',
      brand: false,
      clock: false,
      children: [
        Positioned.fill(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 48),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const NgBigBrand(),
                  const SizedBox(height: 18),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const NgSpinner(size: 20),
                      const SizedBox(width: 10),
                      Flexible(
                        child: Text(
                          widget.serverName.isEmpty
                              ? widget.status ?? ''
                              : _slow
                              ? s.stillTrying(server: widget.serverName)
                              : s.connectingTo(server: widget.serverName),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: NgKit.text(
                            14,
                            20,
                            _slow ? tokens.textPrimary : tokens.textSecondary,
                            weight: _slow ? FontWeight.w600 : FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (_slow) ...[
                    const SizedBox(height: 12),
                    Text(s.slowLine, textAlign: TextAlign.center, style: NgKit.text(14, 20, tokens.textSecondary)),
                    const SizedBox(height: 18),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: NgPillRow(
                        inset: 0,
                        children: [
                          if (focusPills)
                            NgPill(label: s.keepWaiting, autofocus: true, onPressed: _keepWaiting)
                          else
                            NgPillView(label: s.keepWaiting, state: NgPartState.focus),
                          if (widget.onSwitchServer != null)
                            focusPills
                                ? NgPill(label: s.switchServer, icon: 'server', onPressed: widget.onSwitchServer!)
                                : NgPillView(label: s.switchServer, icon: 'server'),
                          if (widget.onWatchDownloads != null)
                            focusPills
                                ? NgPill(label: s.watchDownloads, icon: 'download', onPressed: widget.onWatchDownloads!)
                                : NgPillView(label: s.watchDownloads, icon: 'download'),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

// ignore: unused-code
/// onb-15: the access gate (trial over). Unlock for good (price), Restore a purchase, I have a supporter code,
/// Leave a review. Focus starts on Unlock for good; Back leaves the app.
class NgAccessGate extends StatelessWidget {
  const NgAccessGate({
    super.key,
    required this.body,
    required this.price,
    required this.onUnlock,
    required this.onRestore,
    this.onSupporterCode,
    this.onReview,
    this.debugFocused,
  });

  /// "Your 14-day trial has ended. …".
  final String body;
  final String? price;
  final VoidCallback? onUnlock;
  final VoidCallback? onRestore;
  final VoidCallback? onSupporterCode;
  final VoidCallback? onReview;
  final int? debugFocused;

  @override
  Widget build(BuildContext context) {
    final s = t.ng.s3.onb;
    return NgRowListPage(
      name: 'onb-access-gate',
      title: s.unlockTitle,
      sub: body,
      backHint: s.backLeaves,
      debugFocused: debugFocused,
      rows: [
        NgListEntry(icon: 'bolt', label: s.unlockForGood, caption: s.unlockCaption, value: price, onPressed: onUnlock),
        NgListEntry(icon: 'refresh', label: s.restorePurchase, caption: s.restoreCaption, onPressed: onRestore),
        if (onSupporterCode != null)
          NgListEntry(icon: 'heart', label: s.supporterCode, caption: s.supporterCaption, onPressed: onSupporterCode),
        if (onReview != null)
          NgListEntry(icon: 'star', label: s.leaveReview, caption: s.reviewCaption, onPressed: onReview),
      ],
    );
  }
}
