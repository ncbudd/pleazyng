import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../../i18n/strings.g.dart';
import '../../../../providers/theme_provider.dart';
import '../../../../screens/settings/custom_theme_editor_screen.dart';
import '../../../../screens/settings/settings_utils.dart';
import '../../../../screens/settings/theme_package_screen.dart';
import '../../../../services/settings_service.dart' as settings;
import '../../../../services/supporter/supporter_mode.dart';
import '../../../../services/supporter/supporter_service.dart';
import '../../../../theme/mono_theme.dart';
import '../../../../widgets/supporter_sheet.dart';
import '../../kit/ng_kit_theme.dart';
import '../../kit/ng_pressable.dart';
import '../../theme/ng_tokens.dart';
import '../ng_settings.dart';
import '../ng_settings_rows.dart';

const _builtIns = [
  settings.ThemeMode.system,
  settings.ThemeMode.light,
  settings.ThemeMode.dark,
  settings.ThemeMode.oled,
];

const _presets = [
  settings.ThemeMode.ember,
  settings.ThemeMode.glacier,
  settings.ThemeMode.forest,
  settings.ThemeMode.plum,
  settings.ThemeMode.paper,
];

/// Mirrors Keith's theme screen: release builds without a Supporter mode carry no perk UI.
const _perksCompiled = supporterBuildMode != SupporterMode.off || !kReleaseMode;

/// Appearance › Theme (set-11): a grid of theme cards (Keith's built-ins, presets and the saved custom theme), then
/// Make your own and Bring in a theme file. A locked perk opens the Supporter sheet first, as in Keith's screen.
class NgSetTheme extends StatelessWidget {
  const NgSetTheme({super.key});

  @override
  Widget build(BuildContext context) {
    final p = t.ng.s3.set.theme;
    final theme = context.watch<ThemeProvider>();
    final supporter = context.watch<SupporterService>();
    final perks = _perksCompiled && supporter.isAvailable;
    final locked = !supporter.isUnlocked;
    final modes = [..._builtIns, if (perks) ..._presets, if (perks) settings.ThemeMode.custom];
    return NgSettingsPage(
      title: p.title,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 8),
          child: LayoutBuilder(
            builder: (context, box) {
              const gap = 10.0;
              final width = ((box.maxWidth - gap * 2) / 3).floorToDouble();
              return Wrap(
                spacing: gap,
                runSpacing: 14,
                children: [
                  for (final mode in modes)
                    _ThemeCard(
                      width: width,
                      mode: mode,
                      palette: ThemeProvider.paletteFor(mode, customPalette: theme.customPalette),
                      inUse: theme.themeMode == mode,
                      locked: locked && mode.requiresFullAccess,
                      empty: mode == settings.ThemeMode.custom && theme.customPalette == null,
                      onPressed: () => unawaited(_choose(context, mode)),
                    ),
                ],
              );
            },
          ),
        ),
        if (perks) ...[
          NgPageRow(
            label: p.makeYourOwn,
            caption: p.makeYourOwnHint,
            chevron: true,
            onPressed: () => unawaited(_editCustom(context)),
          ),
          NgPageRow(label: p.themeFile, chevron: true, onPressed: () => unawaited(_openPackage(context))),
        ],
      ],
    );
  }
}

Future<bool> _ensureUnlocked(BuildContext context, settings.ThemeMode mode) async {
  if (!mode.requiresFullAccess) return true;
  final supporter = context.read<SupporterService>();
  if (supporter.isUnlocked) return true;
  await showSupporterSheet(context);
  return supporter.isUnlocked;
}

Future<void> _choose(BuildContext context, settings.ThemeMode mode) async {
  if (!await _ensureUnlocked(context, mode) || !context.mounted) return;
  if (mode == settings.ThemeMode.custom && context.read<ThemeProvider>().customPalette == null) {
    await _openEditor(context);
    return;
  }
  await ngWritePref(context, settings.SettingsService.themeMode, mode);
}

Future<void> _editCustom(BuildContext context) async {
  if (!await _ensureUnlocked(context, settings.ThemeMode.custom) || !context.mounted) return;
  await _openEditor(context);
}

Future<void> _openPackage(BuildContext context) async {
  if (!await _ensureUnlocked(context, settings.ThemeMode.custom) || !context.mounted) return;
  await ngOpenSettingsPage(context, (_) => const ThemePackageScreen());
}

Future<void> _openEditor(BuildContext context) async {
  final theme = context.read<ThemeProvider>();
  final initial = theme.customPalette ?? theme.activePalette;
  await ngOpenSettingsPage(context, (_) => CustomThemeEditorScreen(initialPalette: initial));
}

/// One theme as the board draws it: the theme's own page colour with "Aa", an accent pill and a quiet pill; the name
/// under it (with "in use" on the active one) and the apricot ring while focused.
class _ThemeCard extends StatelessWidget {
  const _ThemeCard({
    required this.width,
    required this.mode,
    required this.palette,
    required this.inUse,
    required this.locked,
    required this.empty,
    required this.onPressed,
  });

  final double width;
  final settings.ThemeMode mode;

  /// Null draws System as Light and Dark halves.
  final MonoPalette? palette;
  final bool inUse;
  final bool locked;
  final bool empty;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final p = t.ng.s3.set.theme;
    final label = themeModeLabel(mode);
    final name = inUse ? '$label · ${p.inUse}' : label;
    return NgPressable(
      onPressed: onPressed,
      chosen: inUse,
      semanticLabel: name,
      builder: (context, state) {
        final tokens = NgTokens.of(context);
        final pal = palette;
        final ink = pal?.text ?? (empty ? MonoPalette.dark.text : MonoPalette.light.text);
        return SizedBox(
          width: width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: width,
                height: (width * .5).roundToDouble(),
                decoration: BoxDecoration(
                  color: pal?.bg ?? (empty ? MonoPalette.dark.bg : null),
                  gradient: pal == null && !empty
                      ? LinearGradient(
                          colors: [
                            MonoPalette.light.bg,
                            MonoPalette.light.bg,
                            MonoPalette.dark.bg,
                            MonoPalette.dark.bg,
                          ],
                          stops: const [0, .5, .5, 1],
                        )
                      : null,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: state.ringed ? tokens.accent : (pal?.outline ?? MonoPalette.dark.outline),
                    width: state.ringed ? 2.5 : 1,
                  ),
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Stack(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(empty ? '+' : 'Aa', style: NgKit.text(13, 18, ink, weight: FontWeight.w700)),
                            const Spacer(),
                            if (!empty)
                              Row(
                                children: [
                                  Container(
                                    width: 44,
                                    height: 16,
                                    decoration: BoxDecoration(
                                      color: Color.alphaBlend(
                                        (pal?.accent ?? MonoPalette.dark.accent).withValues(alpha: .28),
                                        pal?.surface ?? MonoPalette.dark.surface,
                                      ),
                                      borderRadius: BorderRadius.circular(8),
                                      border: Border.all(color: pal?.accent ?? MonoPalette.dark.accent, width: 1.5),
                                    ),
                                  ),
                                  const Spacer(),
                                  Container(
                                    width: 26,
                                    height: 12,
                                    decoration: BoxDecoration(
                                      color: pal?.surface ?? MonoPalette.dark.surface,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(left: 2),
                child: Text(
                  locked ? '$name · ${p.supporter}' : name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: NgKit.text(
                    13,
                    18,
                    state.ringed || inUse ? tokens.textPrimary : tokens.textSecondary,
                    weight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
