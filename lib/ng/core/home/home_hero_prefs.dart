import '../../../services/settings_service.dart';

/// Whether the Home spotlight is shown at all, from his Show hero section setting (default true).
bool ngShowHomeHero(SettingsService? settings) => settings?.read(SettingsService.showHeroSection) ?? true;

/// Whether the Home spotlight may step on by itself, from his hero settings: the Show hero section switch, and the
/// Auto-slide choice of each hero-style row (his custom rows and the managed server hubs). With no hero-style row the
/// spotlight rotates as before; when there are some and every one has Auto-slide off, it stays where it is.
bool ngSpotlightMayAutoSlide(SettingsService? settings) {
  if (settings == null) return true;
  if (!settings.read(SettingsService.showHeroSection)) return false;
  final heroSections = [
    for (final s in settings.read(SettingsService.homeSections))
      if (s.heroStyle) s.heroAutoSlide,
    for (final o in settings.read(SettingsService.managedHubHeroOverrides).values)
      if (o.heroStyle) o.heroAutoSlide,
  ];
  return heroSections.isEmpty || heroSections.any((slides) => slides);
}
