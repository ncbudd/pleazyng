import 'dart:async';

import 'package:flutter/material.dart';

import '../debug/ng_legacy_detector.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../onboarding/ng_onb_page.dart';
import '../theme/ng_tokens.dart';

/// The frame of the full-screen Music tool pages (equaliser, new station, make a mix): the clock top right, a big
/// title with a line under it, and the content under that, starting 48 dp from the left like the boards.
class NgFormPage extends StatelessWidget {
  const NgFormPage({
    super.key,
    required this.name,
    required this.title,
    required this.child,
    this.subtitle,
    this.top = 70,
    this.showClock = true,
  });

  final String name;
  final String title;
  final String? subtitle;
  final Widget child;
  final double top;
  final bool showClock;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return NgSurface(
      name: name,
      child: Material(
        color: tokens.base,
        child: FocusTraversalGroup(
          policy: ReadingOrderTraversalPolicy(),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              if (showClock) const Positioned(top: 27, right: 48, child: NgClock()),
              Positioned(
                left: 48,
                right: 48,
                top: top,
                bottom: 16,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    NgPageTitle(title, size: 30, lineHeight: 36),
                    if (subtitle != null) ...[
                      const SizedBox(height: 8),
                      Text(subtitle!, style: NgKit.text(15, 22, tokens.textSecondary, weight: FontWeight.w500)),
                    ],
                    const SizedBox(height: 18),
                    Expanded(child: child),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Edits [controller] in the kit's input dialog (the on-screen keyboard); returns whether it changed.
Future<bool> ngEditText(
  BuildContext context,
  TextEditingController controller, {
  required String title,
  String? placeholder,
  bool obscure = false,
  bool required = false,
}) async {
  final text = await showNgInputDialog(
    context,
    title: title,
    initial: controller.text,
    placeholder: placeholder,
    obscure: obscure,
    required: required,
  );
  if (text == null || text == controller.text) return false;
  controller.text = text;
  return true;
}
