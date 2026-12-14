import 'package:flutter/material.dart';

import '../kit/ng_capsule.dart';
import 'ng_obsidian.dart';
import 'ng_tokens.dart';

/// Keith's own screens that the NG pages still open ("Classic album view", "Classic artist view") wear the S5
/// colours: a neutral platinum accent on the canvas, quiet white-tint fills, no peach. The screens, their layout
/// and their behaviour stay Keith's; only the colour scheme and text colours are replaced, through a [Theme] laid
/// over the route (the MonoTokens extension is kept as it is).
ThemeData ngClassicTheme(BuildContext context) {
  final tokens = NgTokens.of(context);
  final base = Theme.of(context);
  if (!identical(tokens, NgTokens.tv)) return base;
  const fill = Color(0xFF1A1D23);
  final scheme = base.colorScheme.copyWith(
    brightness: Brightness.dark,
    primary: NgObsidian.platinum,
    onPrimary: NgCapsule.ink,
    primaryContainer: fill,
    onPrimaryContainer: NgObsidian.platinum,
    secondary: tokens.textSecondary,
    onSecondary: NgCapsule.ink,
    secondaryContainer: fill,
    onSecondaryContainer: NgObsidian.platinum,
    tertiary: tokens.textSecondary,
    tertiaryContainer: fill,
    onTertiaryContainer: NgObsidian.platinum,
    surface: NgObsidian.canvas,
    onSurface: tokens.textPrimary,
    onSurfaceVariant: tokens.textTertiary,
    surfaceTint: Colors.transparent,
    surfaceContainerLowest: NgObsidian.canvas,
    surfaceContainerLow: const Color(0xFF0C0E12),
    surfaceContainer: const Color(0xFF111318),
    surfaceContainerHigh: fill,
    surfaceContainerHighest: const Color(0xFF20242B),
    outline: const Color(0x33F5F7FA),
    outlineVariant: const Color(0x1AF5F7FA),
  );
  return base.copyWith(
    colorScheme: scheme,
    scaffoldBackgroundColor: NgObsidian.canvas,
    canvasColor: NgObsidian.canvas,
    focusColor: tokens.focus.fill,
    hoverColor: Colors.transparent,
    highlightColor: Colors.transparent,
    splashFactory: NoSplash.splashFactory,
    textTheme: base.textTheme.apply(bodyColor: tokens.textPrimary, displayColor: tokens.textPrimary),
    iconTheme: base.iconTheme.copyWith(color: tokens.textPrimary),
    appBarTheme: base.appBarTheme.copyWith(
      backgroundColor: Colors.transparent,
      foregroundColor: tokens.textPrimary,
      surfaceTintColor: Colors.transparent,
    ),
  );
}

/// Lays the S5 classic colours over [child] (a Keith screen opened from an NG page).
Widget ngClassicThemed(BuildContext context, Widget child) => Theme(data: ngClassicTheme(context), child: child);
