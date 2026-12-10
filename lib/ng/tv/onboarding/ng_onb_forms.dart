import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_identity.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_progress.dart';
import '../kit/ng_rows.dart';
import '../kit/ng_text_input.dart';
import '../theme/ng_tokens.dart';
import 'ng_onb_page.dart';

/// What a sign-in form reports back: null when it worked, else the reason, shown under [field] (0 address,
/// 1 name, 2 password).
typedef NgFormError = ({int field, String message});

/// The address shortcuts for Jellyfin and Emby.
const List<String> ngMediaBrowserShortcuts = ['https://', 'http://', '.local', ':8096', ':8920', '.com'];

/// onb-07: connect Jellyfin or Emby. Three fields 306 wide at x 51 (address, name, password); Connect and Use
/// Quick Connect at (51, 352) with a note under them; while a field is being edited the keyboard panel sits at x
/// 382 to 912 with the field's label, the shortcuts, the keys, Next field and Done. Focus starts on the first
/// empty field. Back closes the keyboard (text kept), then [onBack].
class NgMediaBrowserForm extends StatefulWidget {
  const NgMediaBrowserForm({
    super.key,
    required this.title,
    required this.onConnect,
    required this.onBack,
    this.onQuickConnect,
    this.initialAddress = '',
    this.debugEditing,
    this.controllers,
    this.busy = false,
    this.error,
  });

  final String title;
  final Future<NgFormError?> Function(String address, String user, String password) onConnect;

  /// The screen's own address, user and password controllers (else the form keeps its own).
  final List<TextEditingController>? controllers;

  /// Work the screen runs itself (checking the address, signing in).
  final bool busy;

  /// An error the screen reports itself.
  final NgFormError? error;
  final VoidCallback onBack;

  /// Jellyfin only; hidden for Emby.
  final VoidCallback? onQuickConnect;
  final String initialAddress;

  /// Goldens: the field being edited.
  final int? debugEditing;

  @override
  State<NgMediaBrowserForm> createState() => _NgMediaBrowserFormState();
}

class _NgMediaBrowserFormState extends State<NgMediaBrowserForm> {
  late final List<TextEditingController> _fields =
      widget.controllers ??
      [TextEditingController(text: widget.initialAddress), TextEditingController(), TextEditingController()];
  final List<FocusNode> _nodes = List.generate(3, (i) => FocusNode(debugLabel: 'onb-field-$i'));
  late int? _editing = widget.debugEditing;
  NgFormError? _error;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    for (final c in _fields) {
      c.addListener(_changed);
    }
  }

  void _changed() => setState(() {});

  @override
  void didUpdateWidget(NgMediaBrowserForm old) {
    super.didUpdateWidget(old);
    final error = widget.error;
    if (error != null && error != old.error) _nodes[error.field.clamp(0, 2)].requestFocus();
  }

  @override
  void dispose() {
    for (final c in _fields) {
      c.removeListener(_changed);
      if (widget.controllers == null) c.dispose();
    }
    for (final n in _nodes) {
      n.dispose();
    }
    super.dispose();
  }

  int get _firstEmpty {
    final i = _fields.indexWhere((c) => c.text.isEmpty);
    return i < 0 ? 0 : i;
  }

  void _close() {
    final was = _editing;
    setState(() => _editing = null);
    if (was != null) WidgetsBinding.instance.addPostFrameCallback((_) => _nodes[was].requestFocus());
  }

  Future<void> _connect() async {
    if (_fields[0].text.trim().isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.onConnect(_fields[0].text.trim(), _fields[1].text, _fields[2].text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = error;
    });
    if (error != null) _nodes[error.field.clamp(0, 2)].requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final s = t.ng.s3.onb;
    final labels = [s.serverAddress, s.userName, s.password];
    final placeholders = ['tower.local:8096', s.userNameHint, s.passwordHint];
    final editing = _editing;
    final debug = widget.debugEditing != null;
    Widget field(int i) {
      final shown = _error ?? widget.error;
      final error = shown?.field == i ? shown!.message : null;
      if (debug) {
        return NgFieldView(
          text: _fields[i].text,
          label: labels[i],
          placeholder: placeholders[i],
          icon: i == 2 ? 'lock' : null,
          obscure: i == 2,
          width: 306,
          mode: editing == i ? NgFieldMode.editing : NgFieldMode.rest,
        );
      }
      return NgTextField(
        controller: _fields[i],
        focusNode: _nodes[i],
        autofocus: i == _firstEmpty,
        editing: editing == i,
        label: labels[i],
        placeholder: placeholders[i],
        icon: i == 2 ? 'lock' : null,
        obscure: i == 2,
        error: error,
        width: 306,
        onOpenKeyboard: () => setState(() => _editing = i),
      );
    }

    final canConnect = _fields[0].text.trim().isNotEmpty;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_editing != null) {
          _close();
        } else {
          widget.onBack();
        }
      },
      child: NgOnbPage(
        name: 'onb-media-browser',
        title: widget.title,
        hints: [(t.ng.s3.kit.keyBack, editing != null ? s.backClosesKeyboard : s.backOtherWays)],
        children: [
          for (var i = 0; i < 3; i++) Positioned(left: 51, top: 132 + i * 72.0, child: field(i)),
          Positioned(
            left: 51,
            top: 352,
            child: NgPillRow(
              inset: 0,
              children: [
                if (debug)
                  NgPillView(label: s.connect)
                else
                  NgPill(
                    label: s.connect,
                    busy: _busy || widget.busy,
                    enabled: canConnect,
                    onPressed: () => unawaited(_connect()),
                  ),
                if (widget.onQuickConnect != null)
                  debug
                      ? NgPillView(label: s.useQuickConnect, icon: 'qr')
                      : NgPill(label: s.useQuickConnect, icon: 'qr', onPressed: widget.onQuickConnect!),
              ],
            ),
          ),
          Positioned(
            left: 48,
            top: 398,
            child: Text(s.addressChecked, style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500)),
          ),
          // The keyboard panel sits on the right edge (x 382 to 912 on the 960 board).
          if (editing != null)
            Positioned(
              right: 48,
              top: 118,
              width: 530,
              height: 318,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  const NgSurfaceBox(width: 530, height: 318, child: SizedBox()),
                  Positioned(
                    left: 18,
                    top: 14,
                    child: Text(
                      labels[editing],
                      style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w600),
                    ),
                  ),
                  Positioned(
                    left: 18,
                    top: 38,
                    child: NgFormKeyboard(
                      key: ValueKey(editing),
                      controller: _fields[editing],
                      initialKey: debug ? 'c' : null,
                      shortcuts: editing == 0 ? ngMediaBrowserShortcuts : const [],
                      onNextField: editing < 2 ? () => setState(() => _editing = editing + 1) : null,
                      onDone: _close,
                      onClose: _close,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// onb-08: Jellyfin Quick Connect. The server line, "open Settings › Quick Connect", the code in six 60 x 80
/// boxes, a waiting line and the pills; "Use a password instead" is focused. Back returns to the address.
class NgQuickConnect extends StatelessWidget {
  const NgQuickConnect({
    super.key,
    required this.title,
    required this.serverLine,
    required this.code,
    required this.onPasswordInstead,
    required this.onNewCode,
    this.error,
    this.debugFocus = false,
  });

  final String title;
  final String serverLine;
  final String code;
  final VoidCallback onPasswordInstead;
  final VoidCallback onNewCode;
  final String? error;
  final bool debugFocus;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final s = t.ng.s3.onb;
    final body = NgKit.text(14, 20, tokens.textSecondary);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) onPasswordInstead();
      },
      child: NgOnbPage(
        name: 'onb-quick-connect',
        title: title,
        hints: [(t.ng.s3.kit.keyBack, s.backToAddress)],
        children: [
          Positioned(
            left: 48,
            top: 122,
            child: Row(
              children: [
                NgGlyph('server', size: 14, color: tokens.textTertiary),
                const SizedBox(width: 6),
                Text(serverLine, style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w500)),
              ],
            ),
          ),
          Positioned(left: 48, top: 156, child: Text(s.quickConnectOpen, style: body)),
          Positioned(
            left: 48,
            top: 176,
            child: Text(s.quickConnectPlace, style: NgKit.text(26, 32, tokens.textPrimary, weight: FontWeight.w700)),
          ),
          Positioned(left: 48, top: 218, child: Text(s.enterCode, style: body)),
          Positioned(
            left: 48,
            top: 246,
            child: NgCodeBoxes(code: code, boxSize: const Size(60, 80), gap: 8, fontSize: 50),
          ),
          Positioned(
            left: 48,
            top: 342,
            child: error != null
                ? NgStatusLine(icon: 'alert', color: NgKit.error, text: error!)
                : NgBusyLine(
                    text: s.waitingApprove,
                    size: 16,
                    gap: 8,
                    style: NgKit.text(14, 20, tokens.textSecondary, weight: FontWeight.w500),
                  ),
          ),
          Positioned(
            left: 51,
            top: 382,
            child: NgPillRow(
              inset: 0,
              children: debugFocus
                  ? [
                      NgPillView(label: s.passwordInstead, icon: 'key', state: NgPartState.focus),
                      NgPillView(label: s.newCode, icon: 'refresh'),
                    ]
                  : [
                      NgPill(label: s.passwordInstead, icon: 'key', autofocus: true, onPressed: onPasswordInstead),
                      NgPill(label: s.newCode, icon: 'refresh', onPressed: onNewCode),
                    ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A Plex server found on the network.
@immutable
class NgFoundServer {
  const NgFoundServer({required this.name, required this.caption, required this.onConnect});

  final String name;

  /// "192.168.1.20:32400 · Plex Media Server 1.42".
  final String caption;
  final VoidCallback onConnect;
}

/// onb-09: Plex server by address. Found servers (x 48 to 568 from y 170, 58 apart, up to three then the list
/// scrolls), "Still looking" while [searching], then the address and token fields (330 wide at x 51 and x 390,
/// y 352; OK opens the input dialog) and Connect, disabled only while the address is empty.
class NgPlexByAddress extends StatefulWidget {
  const NgPlexByAddress({
    super.key,
    required this.found,
    required this.onConnect,
    required this.onBack,
    this.searching = false,
    this.debugFocused,
    this.addressController,
    this.tokenController,
    this.busy = false,
    this.error,
  });

  final List<NgFoundServer> found;
  final Future<String?> Function(String address, String token) onConnect;
  final VoidCallback onBack;
  final bool searching;

  /// The screen's own controllers (else the page keeps its own).
  final TextEditingController? addressController;
  final TextEditingController? tokenController;
  final bool busy;
  final String? error;
  final int? debugFocused;

  @override
  State<NgPlexByAddress> createState() => _NgPlexByAddressState();
}

class _NgPlexByAddressState extends State<NgPlexByAddress> {
  late final TextEditingController _address = widget.addressController ?? TextEditingController();
  late final TextEditingController _token = widget.tokenController ?? TextEditingController();
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    if (widget.addressController == null) _address.dispose();
    if (widget.tokenController == null) _token.dispose();
    super.dispose();
  }

  Future<void> _edit(TextEditingController c, String title, {bool obscure = false}) async {
    final text = await showNgInputDialog(context, title: title, initial: c.text, obscure: obscure, required: false);
    if (text != null && mounted) setState(() => c.text = text);
  }

  Future<void> _connect() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final error = await widget.onConnect(_address.text.trim(), _token.text.trim());
    if (mounted) {
      setState(() {
        _busy = false;
        _error = error;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final s = t.ng.s3.onb;
    final debug = widget.debugFocused != null;
    final found = widget.found;
    final listHeight = (found.length.clamp(0, 3)) * 58.0;
    final lookingTop = 170.0 + (found.isEmpty ? 0 : listHeight + 6);
    Widget foundRow(int i) {
      final f = found[i];
      if (debug) {
        return NgRowView(
          label: f.name,
          caption: f.caption,
          icon: 'server',
          width: 520,
          end: NgRowEnd.value(s.connect),
          state: i == widget.debugFocused ? NgPartState.focus : NgPartState.rest,
        );
      }
      return NgRow(
        label: f.name,
        caption: f.caption,
        icon: 'server',
        width: 520,
        autofocus: i == 0,
        end: NgRowEnd.value(s.connect),
        onPressed: f.onConnect,
      );
    }

    Widget fieldAt(TextEditingController c, String placeholder, String? icon, String title, bool autofocus) => debug
        ? NgFieldView(text: c.text, placeholder: placeholder, icon: icon, width: 330)
        : NgTextField(
            controller: c,
            placeholder: placeholder,
            icon: icon,
            width: 330,
            autofocus: autofocus,
            error: c == _address ? _error ?? widget.error : null,
            onOpenKeyboard: () => unawaited(_edit(c, title, obscure: c == _token)),
          );

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) widget.onBack();
      },
      child: NgOnbPage(
        name: 'onb-plex-address',
        title: s.plexAddress,
        sub: s.plexAddressLine,
        hints: [(t.ng.s3.kit.keyBack, s.backOtherWays)],
        children: [
          if (found.isNotEmpty) ...[
            Positioned(
              left: 48,
              top: 150,
              child: Text(s.foundOnNetwork, style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w600)),
            ),
            Positioned(
              left: 48,
              top: 170,
              width: 520,
              height: listHeight,
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    for (var i = 0; i < found.length; i++)
                      Padding(
                        padding: EdgeInsets.only(top: i == 0 ? 0 : 4),
                        child: foundRow(i),
                      ),
                  ],
                ),
              ),
            ),
          ],
          if (widget.searching)
            Positioned(
              left: 48,
              top: found.isEmpty ? 170 : lookingTop,
              child: NgBusyLine(
                text: s.stillLooking,
                size: 14,
                style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500),
              ),
            ),
          Positioned(
            left: 48,
            top: 330,
            child: Text(s.enterYourself, style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w600)),
          ),
          Positioned(left: 51, top: 352, child: fieldAt(_address, s.addressHint, null, s.serverAddress, found.isEmpty)),
          Positioned(left: 390, top: 352, child: fieldAt(_token, s.tokenHint, 'key', s.accessToken, false)),
          Positioned(
            left: 51,
            top: 408,
            child: debug
                ? NgPillView(label: s.connect, state: _address.text.isEmpty ? NgPartState.off : NgPartState.rest)
                : ListenableBuilder(
                    listenable: _address,
                    builder: (context, _) => NgPill(
                      label: s.connect,
                      busy: _busy || widget.busy,
                      enabled: _address.text.trim().isNotEmpty,
                      onPressed: () => unawaited(_connect()),
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
