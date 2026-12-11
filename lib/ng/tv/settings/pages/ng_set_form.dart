import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../i18n/strings.g.dart';
import '../../../../navigation/tv_screen_hooks.dart';
import '../../kit/ng_buttons.dart';
import '../../kit/ng_dialogs.dart';
import '../../kit/ng_kit_theme.dart';
import '../../kit/ng_rows.dart';
import '../../kit/ng_text_input.dart';
import '../../onboarding/ng_onb_forms.dart';
import '../../theme/ng_tokens.dart';
import '../ng_settings.dart';
import '../ng_settings_rows.dart';

/// A settings form (set-19, the add or edit playlist page): a label over each field, switches and choices as rows,
/// then the save pill and Cancel. A text field opens the input dialog and keeps the text in Keith's controller.
/// Keith's screen decides which fields exist, checks them and saves; this paints them in order.
Widget? ngForm(BuildContext context, TvSettingsFormRequest r) {
  if (NgSettingsScope.maybeOf(context) == null) return null;
  return _Form(request: r);
}

class _Form extends StatefulWidget {
  const _Form({required this.request});

  final TvSettingsFormRequest request;

  @override
  State<_Form> createState() => _FormState();
}

class _FormState extends State<_Form> {
  final FocusNode _primary = FocusNode(debugLabel: 'form: primary');

  TvSettingsFormRequest get request => widget.request;

  @override
  void dispose() {
    _primary.dispose();
    super.dispose();
  }

  Future<void> _edit(BuildContext context, TvSettingsFormText f) async {
    final multi = f.lines;
    final initial = multi
        ? f.controller.text.split(RegExp(r'\s+')).where((v) => v.isNotEmpty).join(' ')
        : f.controller.text;
    final text = await showNgInputDialog(
      context,
      title: f.label,
      initial: initial,
      placeholder: f.placeholder,
      obscure: f.obscure,
      required: false,
      shortcuts: f.obscure ? const [] : ngMediaBrowserShortcuts,
    );
    if (text == null) return;
    final value = multi ? text.split(RegExp(r'\s+')).where((v) => v.isNotEmpty).join('\n') : text.trim();
    f.controller.text = value;
    f.onChanged?.call(value);
  }

  List<Widget> _field(BuildContext context, TvSettingsFormField f) {
    final tokens = NgTokens.of(context);
    switch (f) {
      case TvSettingsFormText():
        return [
          NgSettingsLabel(f.label),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
            child: NgTextField(
              controller: f.controller,
              placeholder: f.placeholder ?? '',
              obscure: f.obscure,
              enabled: !request.busy,
              helper: f.helper,
              onOpenKeyboard: () => unawaited(_edit(context, f)),
            ),
          ),
        ];
      case TvSettingsFormChoice():
        return [
          NgRow(
            label: f.label,
            caption: f.caption,
            end: NgRowEnd.value(
              [
                    for (final (value, label) in f.options)
                      if (value == f.value) label,
                  ].firstOrNull ??
                  '',
            ),
            enabled: f.onChanged != null,
            onPressed: f.onChanged == null
                ? null
                : () => unawaited(() async {
                    final picked = await showNgChoiceDialog<String>(
                      context,
                      title: f.label,
                      options: [for (final (value, label) in f.options) (value, label)],
                      current: f.value,
                    );
                    if (picked != null) f.onChanged!(picked);
                  }()),
          ),
        ];
      case TvSettingsFormSwitch():
        return [
          NgSwitchRow(
            label: f.label,
            caption: f.caption,
            value: f.value,
            enabled: f.onChanged != null,
            onChanged: (v) => f.onChanged?.call(v),
          ),
        ];
      case TvSettingsFormButton():
        return [
          NgPageRow(
            label: f.label,
            caption: f.caption,
            chevron: true,
            enabled: f.onPressed != null,
            onPressed: f.onPressed,
          ),
        ];
      case TvSettingsFormNote():
        return [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 2),
            child: Text(f.text, style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500)),
          ),
        ];
      case TvSettingsFormHeading():
        return [NgSettingsLabel(f.text)];
    }
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final message = request.message;
    return NgSettingsPage(
      title: request.title,
      children: [
        if (message != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 6, 12, 4),
            child: Text(
              message,
              style: NgKit.text(
                14,
                20,
                request.messageIsError ? NgKit.error : tokens.textSecondary,
                weight: FontWeight.w600,
              ),
            ),
          ),
        for (var i = 0; i < request.fields.length; i++)
          if (i == request.fields.length - 1)
            NgDownTo(
              target: _primary,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: _field(context, request.fields[i]),
              ),
            )
          else
            ..._field(context, request.fields[i]),
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 18, 0, 6),
          child: NgPillRow(
            inset: 12,
            children: [
              NgPill(
                focusNode: _primary,
                label: request.primaryLabel,
                icon: 'check',
                busy: request.busy,
                enabled: request.onPrimary != null,
                onPressed: request.onPrimary,
              ),
              NgPill(label: t.ng.s3.kit.cancel, onPressed: () => Navigator.of(context).maybePop()),
            ],
          ),
        ),
      ],
    );
  }
}
