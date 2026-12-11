import 'package:flutter/material.dart';

import '../../../navigation/ui_hooks.dart';
import '../../../widgets/bottom_sheet_page_scaffold.dart';

/// Base class for video control bottom sheets providing common UI structure
class BaseVideoControlSheet extends StatelessWidget {
  final String title;
  final IconData icon;
  final Widget child;
  final Color? iconColor;
  final VoidCallback? onBack;

  /// The TV front end may draw its own sheet frame around [child] (the player's options pages); the other sheets
  /// that use this base already carry their own TV body.
  final bool tvFrame;

  const BaseVideoControlSheet({
    super.key,
    required this.title,
    required this.icon,
    required this.child,
    this.iconColor,
    this.onBack,
    this.tvFrame = false,
  });

  @override
  Widget build(BuildContext context) {
    if (tvFrame) {
      final framed = UiHooks.tvScreens?.infoSheet?.call(
        context,
        TvInfoSheetRequest(title: title, onBack: onBack, child: child),
      );
      if (framed != null) return framed;
    }
    return BottomSheetPageScaffold(
      title: title,
      icon: icon,
      iconColor: iconColor,
      onBack: onBack,
      titleStyle: const TextStyle(fontSize: 18, fontWeight: .bold),
      showHeaderBorder: false,
      showHeaderDivider: true,
      child: child,
    );
  }
}
