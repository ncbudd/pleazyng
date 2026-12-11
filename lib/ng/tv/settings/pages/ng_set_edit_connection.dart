import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../i18n/strings.g.dart';
import '../../../../navigation/tv_screen_hooks.dart';
import '../../kit/ng_buttons.dart';
import '../../kit/ng_dialogs.dart';
import '../../kit/ng_kit_theme.dart';
import '../../kit/ng_text_input.dart';
import '../../onboarding/ng_onb_forms.dart';
import '../../theme/ng_tokens.dart';
import '../ng_settings.dart';
import '../ng_settings_rows.dart';

/// Edit connection (srv-04): the server address field, Test and save, Cancel and Remove this connection. Keith's
/// screen keeps the text, the test and the save; this paints them. Keith only edits the address (the sign-in is
/// kept), so the board's name and password fields are not shown.
Widget? ngEditConnection(BuildContext context, TvSettingsEditConnectionRequest r) {
  if (NgSettingsScope.maybeOf(context) == null) return null;
  return _EditConnection(request: r);
}

class _EditConnection extends StatefulWidget {
  const _EditConnection({required this.request});

  final TvSettingsEditConnectionRequest request;

  @override
  State<_EditConnection> createState() => _EditConnectionState();
}

class _EditConnectionState extends State<_EditConnection> {
  final FocusNode _save = FocusNode(debugLabel: 'edit connection: save');
  TvSettingsEditConnectionRequest get request => widget.request;

  @override
  void dispose() {
    _save.dispose();
    super.dispose();
  }

  /// The wide field is nearer to Cancel than to Test and save by geometry; Down goes to Test and save.
  KeyEventResult _fieldKey(FocusNode node, KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.arrowDown || !_save.canRequestFocus) return KeyEventResult.ignored;
    if (event is KeyDownEvent) _save.requestFocus();
    return KeyEventResult.handled;
  }

  Future<void> _edit(BuildContext context) async {
    final s = t.ng.s3.set.editConnection;
    final text = await showNgInputDialog(
      context,
      title: s.address,
      initial: request.controller.text,
      placeholder: 'tower.local:8096',
      shortcuts: ngMediaBrowserShortcuts,
    );
    if (text != null) request.controller.text = text.trim();
  }

  @override
  Widget build(BuildContext context) {
    final s = t.ng.s3.set.editConnection;
    final tokens = NgTokens.of(context);
    final error = request.error;
    return NgSettingsPage(
      title: request.serverName,
      children: [
        NgSettingsLabel(s.address),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
          child: Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _fieldKey,
            child: NgTextField(
              controller: request.controller,
              placeholder: 'tower.local:8096',
              enabled: !request.busy,
              error: error,
              helper: s.addressHelp(product: request.product),
              autofocus: true,
              onOpenKeyboard: () => unawaited(_edit(context)),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 18, 0, 6),
          child: ListenableBuilder(
            listenable: request.controller,
            builder: (context, _) => NgPillRow(
              inset: 12,
              children: [
                NgPill(
                  focusNode: _save,
                  label: s.testAndSave,
                  icon: 'check',
                  busy: request.busy,
                  enabled: !request.busy && request.controller.text.trim().isNotEmpty,
                  onPressed: request.onSave,
                ),
                NgPill(label: t.ng.s3.kit.cancel, onPressed: request.onCancel),
              ],
            ),
          ),
        ),
        if (request.onRemove != null) NgPageRow(label: s.remove, destructive: true, onPressed: request.onRemove),
        if (error == null && !request.busy)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
            child: Text(s.note, style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500)),
          ),
      ],
    );
  }
}
