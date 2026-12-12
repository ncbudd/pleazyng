import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../i18n/strings.g.dart';
import '../theme/ng_tokens.dart';
import 'ng_buttons.dart';
import 'ng_kit_theme.dart';
import 'ng_overlays.dart';
import 'ng_rows.dart';
import 'ng_text_input.dart';

/// The dialog kinds of S3-KIT kit 5 and dlg-01 to dlg-04, all through [showNgOverlay]. Each opens with focus on
/// the safe choice or the current value; Back equals the safe choice.

/// A confirm (dlg-01) or destructive confirm (dlg-02): the safe choice first and focused. Returns true only when
/// [confirmLabel] was pressed.
Future<bool> showNgConfirm(
  BuildContext context, {
  required String title,
  required String confirmLabel,
  required String keepLabel,
  String? body,
  bool destructive = false,
  String? confirmIcon,
}) async {
  final result = await showNgOverlay<bool>(
    context,
    name: destructive ? 'dlg-destructive' : 'dlg-confirm',
    builder: (context) => NgCentered(
      child: NgDialogCard(
        title: title,
        body: body,
        actions: [
          NgPill(label: keepLabel, autofocus: true, onPressed: () => Navigator.of(context).pop(false)),
          NgPill(
            label: confirmLabel,
            icon: confirmIcon,
            destructive: destructive,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    ),
  );
  return result ?? false;
}

/// A choice list dialog (kit 5): opens on the current choice; OK picks and closes. No buttons.
Future<T?> showNgChoiceDialog<T>(
  BuildContext context, {
  required String title,
  required List<(T value, String label)> options,
  T? current,
}) => showNgOverlay<T>(
  context,
  name: 'dlg-choice',
  builder: (context) {
    final start = options.indexWhere((o) => o.$1 == current);
    return NgCentered(
      child: NgDialogCard(
        title: title,
        padding: const EdgeInsets.fromLTRB(24, 22, 24, 16),
        content: Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (var i = 0; i < options.length; i++)
                Padding(
                  padding: EdgeInsets.only(top: i == 0 ? 0 : ngRowGap),
                  child: NgChoiceRow(
                    label: options[i].$2,
                    chosen: options[i].$1 == current,
                    small: true,
                    width: 372,
                    autofocus: i == (start < 0 ? 0 : start),
                    onPressed: () => Navigator.of(context).pop(options[i].$1),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  },
);

/// A choice list as the right-hand sheet every other panel uses (flush right, full height, small rows). Pages that
/// used the centred [showNgChoiceDialog] for a quick pick (Explore search, Downloads More) use this so their popups
/// open in the same place as the rest. Back closes; OK picks and closes.
Future<T?> showNgChoiceSheet<T>(
  BuildContext context, {
  required String title,
  required List<(T value, String label)> options,
  T? current,
  double width = 300,
}) => showNgOverlay<T>(
  context,
  dim: NgKit.sheetDim,
  motion: NgOverlayMotion.fromRight,
  name: 'sheet-choice',
  builder: (context) {
    final start = options.indexWhere((o) => o.$1 == current);
    return NgSheetFrame(
      title: title,
      width: width,
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onKeyEvent: (_, event) {
          if (event.logicalKey == LogicalKeyboardKey.arrowLeft || event.logicalKey == LogicalKeyboardKey.arrowRight) {
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: FocusTraversalGroup(
          policy: OrderedTraversalPolicy(),
          child: NgSheetList(
            children: [
              for (var i = 0; i < options.length; i++)
                NgChoiceRow(
                  label: options[i].$2,
                  chosen: options[i].$1 == current,
                  autofocus: i == (start < 0 ? 0 : start),
                  onPressed: () => Navigator.of(context).pop(options[i].$1),
                ),
            ],
          ),
        ),
      ),
    );
  },
);

/// The input dialog (dlg-04): card 566 wide at y 62, 36 side padding, the title, the field (494 wide) in edit
/// mode, the keyboard under it from y 184 with Save and Cancel. Save is disabled while [required] text is empty.
/// Back (or Cancel) returns null; Save returns the text.
Future<String?> showNgInputDialog(
  BuildContext context, {
  required String title,
  String initial = '',
  String? placeholder,
  String? saveLabel,
  bool obscure = false,
  bool required = true,
  List<String> shortcuts = const [],
}) => showNgOverlay<String>(
  context,
  name: 'dlg-input',
  builder: (context) => _NgInputDialog(
    title: title,
    initial: initial,
    placeholder: placeholder,
    saveLabel: saveLabel ?? t.ng.s3.kit.save,
    obscure: obscure,
    required: required,
    shortcuts: shortcuts,
  ),
);

class _NgInputDialog extends StatefulWidget {
  const _NgInputDialog({
    required this.title,
    required this.initial,
    required this.saveLabel,
    required this.obscure,
    required this.required,
    required this.shortcuts,
    this.placeholder,
  });

  final String title;
  final String initial;
  final String? placeholder;
  final String saveLabel;
  final bool obscure;
  final bool required;
  final List<String> shortcuts;

  @override
  State<_NgInputDialog> createState() => _NgInputDialogState();
}

class _NgInputDialogState extends State<_NgInputDialog> {
  late final TextEditingController _text = TextEditingController(text: widget.initial)..addListener(_changed);

  void _changed() => setState(() {});

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _save() {
    if (widget.required && _text.text.trim().isEmpty) return;
    Navigator.of(context).pop(_text.text);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return Stack(
      children: [
        Positioned(
          left: 197,
          top: 62,
          child: NgSurfaceBox(
            width: 566,
            padding: const EdgeInsets.fromLTRB(36, 22, 36, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(widget.title, style: NgKit.text(20, 26, tokens.textPrimary, weight: FontWeight.w700)),
                const SizedBox(height: 14),
                NgFieldView(
                  text: _text.text,
                  mode: NgFieldMode.editing,
                  placeholder: widget.placeholder ?? '',
                  obscure: widget.obscure,
                  width: 494,
                ),
                const SizedBox(height: 12),
                NgFormKeyboard(
                  controller: _text,
                  shortcuts: widget.shortcuts,
                  doneLabel: widget.saveLabel,
                  doneGlyph: null,
                  onDone: _save,
                  onCancel: () => Navigator.of(context).pop(),
                  onClose: () => Navigator.of(context).pop(),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
