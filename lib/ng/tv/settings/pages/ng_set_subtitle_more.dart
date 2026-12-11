import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../../../i18n/presentation_formats.dart';
import '../../../../i18n/strings.g.dart';
import '../../../../screens/settings/settings_utils.dart';
import '../../../../screens/settings/subtitle_style_preview.dart';
import '../../../../services/settings_service.dart';
import '../../../../widgets/settings_builder.dart';
import '../../kit/ng_dialogs.dart';
import '../../kit/ng_glyph.dart';
import '../../kit/ng_rows.dart';
import '../ng_settings.dart';
import '../ng_settings_rows.dart';

const _sizes = <int>[20, 24, 28, 32, 36, 38, 42, 46, 50, 56, 64, 72, 84, 100, 120];
const _positions = <int>[0, 10, 20, 30, 40, 50, 60, 70, 80, 85, 90, 95, 100, 110, 120, 130, 150];
const _borders = <int>[0, 1, 2, 3, 4, 5, 6, 8, 10, 12];
const _opacities = <int>[0, 10, 20, 30, 40, 50, 60, 70, 80, 90, 100];
const _colours = <String>['#FFFFFF', '#FFE08A', '#8AE4FF', '#9BF0A6', '#FFB0B0', '#000000'];

/// Subtitle style, more options: every setting of the full styling page (ASS override, render resolution, size,
/// colours, position, margins, bold, italic, border, background) as NG rows with the live sample floating above.
class NgSetSubtitleMore extends StatefulWidget {
  const NgSetSubtitleMore({super.key});

  @override
  State<NgSetSubtitleMore> createState() => _NgSetSubtitleMoreState();
}

class _NgSetSubtitleMoreState extends State<NgSetSubtitleMore> {
  SubtitleStylePreviewOverlay? _preview;

  @override
  void initState() {
    super.initState();
    // After the first frame: the root overlay this inserts into does not exist yet while initState runs.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _preview = SubtitleStylePreviewOverlay.insert(context);
    });
  }

  @override
  void dispose() {
    _preview?.remove();
    _preview = null;
    clearSubtitleStylePreviewOverrides();
    super.dispose();
  }

  String _assLabel(SubAssOverride v) => switch (v) {
    SubAssOverride.no => t.common.no,
    SubAssOverride.yes => t.common.yes,
    SubAssOverride.scale => t.subtitlingStyling.overrideScale,
    SubAssOverride.force => t.subtitlingStyling.overrideForce,
    SubAssOverride.strip => t.subtitlingStyling.overrideStrip,
  };

  String _resolutionLabel(SubtitleRenderResolution v) => switch (v) {
    SubtitleRenderResolution.screen => t.subtitlingStyling.renderResolutionScreen,
    SubtitleRenderResolution.video => t.subtitlingStyling.renderResolutionVideo,
    SubtitleRenderResolution.threeQuarter => '¾',
    SubtitleRenderResolution.half => '½',
    SubtitleRenderResolution.third => '⅓',
    SubtitleRenderResolution.quarter => '¼',
  };

  String _position(int v) {
    // The slider end is narrow: "Top" fits, "Bottom" does not, so the bottom edge reads as its 100%.
    if (v == 0) return t.subtitlingStyling.positionTop;
    return formatPercent(v / 100);
  }

  @override
  Widget build(BuildContext context) {
    final s = t.subtitlingStyling;
    final exoActive = SettingsService.selectedVideoEngine == 'exoplayer';
    final resolutions = Platform.isAndroid
        ? const [
            SubtitleRenderResolution.screen,
            SubtitleRenderResolution.threeQuarter,
            SubtitleRenderResolution.half,
            SubtitleRenderResolution.third,
            SubtitleRenderResolution.quarter,
          ]
        : (Platform.isIOS || Platform.isMacOS)
        ? const [SubtitleRenderResolution.screen, SubtitleRenderResolution.video]
        : const <SubtitleRenderResolution>[];
    void preview(Pref<Object?> pref, Object? v) => setSubtitleStylePreviewOverride(pref.key, v);
    return NgSettingsPage(
      title: t.screens.subtitleStyling,
      children: [
        NgSettingsLabel(s.text),
        NgPrefChoice<SubAssOverride>(
          pref: SettingsService.subAssOverride,
          label: s.assOverride,
          caption: s.assOverrideDescription,
          options: [for (final v in SubAssOverride.values) (v, _assLabel(v))],
        ),
        if (resolutions.isNotEmpty)
          NgPrefChoice<SubtitleRenderResolution>(
            pref: SettingsService.subtitleRenderResolution,
            label: s.renderResolution,
            caption: s.renderResolutionDescription,
            options: [for (final v in resolutions) (v, _resolutionLabel(v))],
          ),
        NgPrefSlider(
          pref: SettingsService.subtitleFontSize,
          label: s.fontSize,
          values: _sizes,
          format: (v) => formatDecimal(v, maximumDecimals: 0),
        ),
        NgPrefColour(
          pref: SettingsService.subtitleTextColor,
          label: s.textColor,
          description: s.textColorDescription,
          onPreview: (v) => preview(SettingsService.subtitleTextColor, v),
          onPreviewEnd: () => preview(SettingsService.subtitleTextColor, null),
        ),
        NgPrefSlider(pref: SettingsService.subtitlePosition, label: s.position, values: _positions, format: _position),
        if (!exoActive) NgPrefSwitch(pref: SettingsService.subtitleUseMargins, label: s.useMargins),
        if (exoActive) NgPrefSwitch(pref: SettingsService.subtitleAnchorToScreen, label: s.anchorToScreen),
        NgPrefSwitch(pref: SettingsService.subtitleBold, label: s.bold),
        NgPrefSwitch(pref: SettingsService.subtitleItalic, label: s.italic),
        NgSettingsLabel(s.border),
        NgPrefSlider(
          pref: SettingsService.subtitleBorderSize,
          label: s.borderSize,
          values: _borders,
          format: (v) => formatDecimal(v, maximumDecimals: 0),
        ),
        NgPrefColour(
          pref: SettingsService.subtitleBorderColor,
          label: s.borderColor,
          description: s.borderColorDescription,
          onPreview: (v) => preview(SettingsService.subtitleBorderColor, v),
          onPreviewEnd: () => preview(SettingsService.subtitleBorderColor, null),
        ),
        NgSettingsLabel(s.background),
        NgPrefSlider(
          pref: SettingsService.subtitleBackgroundOpacity,
          label: s.backgroundOpacity,
          values: _opacities,
          format: (v) => formatPercent(v / 100),
        ),
        NgPrefColour(
          pref: SettingsService.subtitleBackgroundColor,
          label: s.backgroundColor,
          description: s.backgroundColorDescription,
          onPreview: (v) => preview(SettingsService.subtitleBackgroundColor, v),
          onPreviewEnd: () => preview(SettingsService.subtitleBackgroundColor, null),
        ),
      ],
    );
  }
}

/// A colour row: the swatch at the right; OK offers a few common colours and Custom, which opens his colour
/// picker (any colour). Each pick is saved at once.
class NgPrefColour extends StatelessWidget {
  const NgPrefColour({
    super.key,
    required this.pref,
    required this.label,
    required this.description,
    this.onPreview,
    this.onPreviewEnd,
  });

  final Pref<String> pref;
  final String label;
  final String description;
  final ValueChanged<String>? onPreview;
  final VoidCallback? onPreviewEnd;

  static const _custom = 'custom';

  @override
  Widget build(BuildContext context) => SettingsBuilder(
    prefs: [pref],
    builder: (context) {
      final hex = SettingsService.instance.read(pref).toUpperCase();
      return NgRow(
        label: label,
        end: NgRowEnd.custom(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: hexToColor(hex),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0x55FFFFFF)),
                ),
                child: const SizedBox(width: 40, height: 20),
              ),
              const SizedBox(width: 10),
              const NgGlyph('chev', size: 14),
            ],
          ),
        ),
        onPressed: () async {
          final names = [
            t.ng.s3.set.subtitleStyle.colourWhite,
            t.ng.s3.set.subtitleStyle.colourSoftYellow,
            t.ng.s3.set.subtitleStyle.colourSky,
            t.ng.s3.set.subtitleStyle.colourMint,
            t.ng.s3.set.subtitleStyle.colourRose,
            t.ng.s3c.subtitleMore.colourBlack,
          ];
          final picked = await showNgChoiceDialog<String>(
            context,
            title: label,
            options: [
              for (var i = 0; i < _colours.length; i++) (_colours[i], names[i]),
              (_custom, t.ng.s3c.subtitleMore.custom),
            ],
            current: _colours.contains(hex) ? hex : _custom,
          );
          if (picked == null || !context.mounted) return;
          if (picked == _custom) {
            showColorInputDialog(
              context: context,
              title: label,
              description: description,
              currentHex: hex,
              onSave: (v) => ngWritePref(context, pref, v),
              onPreview: onPreview,
              onPreviewEnd: onPreviewEnd,
            );
            return;
          }
          unawaited(ngWritePref(context, pref, picked));
        },
      );
    },
  );
}
