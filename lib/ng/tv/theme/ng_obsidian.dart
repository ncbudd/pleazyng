import 'package:flutter/widgets.dart';

/// "Obsidian Cinema and Adaptive Liquid Glass" (S4): the one place the modern look's raw values live. [NgTokens]
/// reads its palette from here; the glass, focus, scrim and ambient widgets read the material and motion values.
///
/// Chrome is neutral platinum on an OLED canvas. The only colour is the accent, which is not a constant: it is
/// extracted from the focused item's art ([NgAccent]) and shows as the ambient bloom, the card underglow and the
/// progress bars.
abstract final class NgObsidian {
  /// The OLED canvas: not pure black, which smears on OLED panels.
  static const Color canvas = Color(0xFF07080B);

  /// Primary text, and the bright variant used for episode lines and the focused card title.
  static const Color platinum = Color(0xFFF5F7FA);
  static const Color platinumBright = Color(0xFFF8FAFC);

  /// Synopsis (the spec's #A8B0BC), unfocused card titles (#B8C0CC), clock and muted metadata (#D1D5DB).
  static const Color textTertiary = Color(0xFFA8B0BC);
  static const Color textBody = Color(0xFFB8C0CC);
  static const Color textSecondary = Color(0xFFD1D5DB);
  static const Color textQuiet = Color(0xFF8B95A5);

  /// The accent while no art is focused or the art has no colour: a cool, quiet platinum grey.
  static const Color neutralAccent = Color(0xFF6B778C);

  /// The spring every spatial move uses (card elevation, rail expansion, the tab pill, modal entrance).
  static const Curve spring = Cubic(0.22, 1, 0.36, 1);

  // --- Glass (rail, tab bar, modals only; never on cards) ---
  static const double glassBlur = 20;
  static const double glassSaturation = 1.4;
  static const double glassFillLow = 0.06;
  static const double glassFillHigh = 0.10;
  static const double glassBorder = 0.12;
  static const double glassTopRim = 0.22;
  static const double glassInnerHighlight = 0.12;
  static const double glassInnerHighlightModal = 0.14;

  // --- Focus (S4 section D) ---
  /// An unfocused card gently recedes.
  static const double restBrightness = 0.84;
  static const double focusScale = 1.03;
  static const double focusRingWidth = 1.6;
  static const double focusRingGap = 1.25;
  static const double focusRingAlpha = 0.92;

  /// Room kept between a focused first card's ring and the rail divider (scroll padding; resting cards are scrolled
  /// back by the same amount so they line up with the row titles).
  static const double leadInset = 14;

  // --- Ambient ---
  static const Duration bloomFade = Duration(milliseconds: 450);
  static const Duration accentDebounce = Duration(milliseconds: 120);
  static const Duration heroCrossfade = Duration(milliseconds: 350);
  static const Duration kenBurns = Duration(seconds: 28);
  static const double kenBurnsScale = 1.045;

  /// Whether the hero art drifts (Ken Burns). Off by default: a repeating animation keeps the GPU
  /// re-rastering every layer at 60 fps while the user does nothing (perf audit 2026-12-12, item 1).
  static bool drift = false;
}
