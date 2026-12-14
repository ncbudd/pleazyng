import '../../../services/settings_service.dart';

/// Whether the Home spotlight is shown at all, from his Show hero section setting (default true).
bool ngShowHomeHero(SettingsService? settings) => settings?.read(SettingsService.showHeroSection) ?? true;

/// An explicit choice belongs to the row owning the current pick. A
/// separate row must never override it.
bool ngSpotlightMayAutoSlide(SettingsService? settings, {bool? rowAutoSlide}) =>
    ngShowHomeHero(settings) && (rowAutoSlide ?? true);
