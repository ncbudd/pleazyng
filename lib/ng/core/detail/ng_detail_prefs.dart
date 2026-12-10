import 'ng_play_rule.dart';

/// Where the detail pages read the viewer's NG settings (set-04 "When I press Play", set-02 "Title logos"). The NG
/// prefs layer (NgPrefs) installs these when it is in the build; until then the board defaults apply, so the pages
/// never depend on it. Tests set them directly.
abstract final class NgDetailPrefs {
  /// "When I press Play" for a title with no rule of its own: best available, or the last choice.
  static NgPlayRule Function() playRule = () => NgPlayRule.best;

  /// Whether the hero shows the title's clear logo (true) or its text title (false).
  static bool Function() titleLogos = () => true;
}
