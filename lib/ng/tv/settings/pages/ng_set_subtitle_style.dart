import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../i18n/presentation_formats.dart';
import '../../../../i18n/strings.g.dart';
import '../../../../screens/settings/settings_utils.dart';
import '../../../../screens/settings/subtitle_style_preview.dart';
import 'ng_set_subtitle_more.dart';
import '../../../../services/settings_service.dart';
import '../../../../widgets/settings_builder.dart';
import '../../../../navigation/tv_screen_hooks.dart';
import '../../kit/ng_dialogs.dart';
import '../../kit/ng_kit_theme.dart';
import '../../kit/ng_overlays.dart';
import '../../kit/ng_take_focus.dart';
import '../../theme/ng_tokens.dart';
import '../../kit/ng_glyph.dart';
import '../../kit/ng_rows.dart';
import '../ng_settings.dart';
import '../ng_settings_rows.dart';

/// Size steps as a share of Keith's default font size (38).
const _defaultFont = 38;
const _sizePercents = <int>[60, 80, 90, 100, 110, 125, 150, 175, 200];
final _sizes = <int>[for (final p in _sizePercents) p * _defaultFont ~/ 100];

/// Outline thickness: none, thin (Keith's default), medium, thick.
const _outlines = <int>[0, 3, 5, 8];

/// Box opacity steps: 0 is "Off".
const _boxes = <int>[0, 20, 40, 60, 80, 100];

/// Height steps: Keith stores 100 for the bottom edge and 0 for the top; the slider grows toward the top.
const _heights = <int>[100, 95, 90, 85, 80, 70, 60, 50];

const _colours = <String>['#FFFFFF', '#FFE08A', '#8AE4FF', '#9BF0A6', '#FFB0B0'];

/// Subtitle style (set-07): size, colour, outline, box and height with a live preview.
class NgSetSubtitleStyle extends StatelessWidget {
  const NgSetSubtitleStyle({super.key});

  @override
  Widget build(BuildContext context) {
    final s = t.ng.s3.set.subtitleStyle;
    return NgSettingsPage(
      title: s.title,
      children: [
        NgPrefSlider(
          pref: SettingsService.subtitleFontSize,
          label: s.size,
          values: _sizes,
          format: (v) => formatPercent((v * 100 / _defaultFont).round() / 100),
        ),
        _ColourRow(pref: SettingsService.subtitleTextColor, label: s.colour),
        NgPrefChoice<int>(
          pref: SettingsService.subtitleBorderSize,
          label: s.outline,
          options: [
            (_outlines[0], s.outlineNone),
            (_outlines[1], s.outlineThin),
            (_outlines[2], s.outlineMedium),
            (_outlines[3], s.outlineThick),
          ],
        ),
        NgPrefSlider(
          pref: SettingsService.subtitleBackgroundOpacity,
          label: s.box,
          values: _boxes,
          format: (v) => v == 0 ? s.boxOff : formatPercent(v / 100),
        ),
        NgPrefSlider(
          pref: SettingsService.subtitlePosition,
          label: s.height,
          values: _heights,
          descending: true,
          format: (v) => v >= 100
              ? s.heightLow
              : v <= 50
              ? s.heightHigh
              : formatPercent((100 - v) / 100),
        ),
        NgSettingsLabel(s.preview),
        const Padding(padding: EdgeInsets.fromLTRB(12, 4, 12, 8), child: _Preview()),
        NgPageRow(label: s.moreOptions, page: (_) => const NgSetSubtitleMore()),
      ],
    );
  }
}

/// His in-player subtitle style sheet (dlg-05 over set-07): the same rows as the settings page with the live
/// preview on top; every change is saved by the row and applied to the playing video by his method.
Widget? ngSubtitleStyleSheet(BuildContext context, TvSubtitleStyleRequest request) =>
    NgSubtitleStyleBody(request: request);

final _styleSheetPrefs = <Pref<Object?>>[
  SettingsService.subtitleFontSize,
  SettingsService.subtitlePosition,
  SettingsService.subtitleTextColor,
  SettingsService.subtitleBold,
  SettingsService.subtitleItalic,
  SettingsService.subtitleBorderSize,
  SettingsService.subtitleBorderColor,
  SettingsService.subtitleBackgroundOpacity,
  SettingsService.subtitleBackgroundColor,
];

class NgSubtitleStyleBody extends StatefulWidget {
  const NgSubtitleStyleBody({super.key, required this.request});

  final TvSubtitleStyleRequest request;

  @override
  State<NgSubtitleStyleBody> createState() => _NgSubtitleStyleBodyState();
}

class _NgSubtitleStyleBodyState extends State<NgSubtitleStyleBody> {
  late final Listenable _changes = SettingsService.instance.listenableOfAll(_styleSheetPrefs);

  @override
  void initState() {
    super.initState();
    _changes.addListener(_changed);
  }

  @override
  void dispose() {
    _changes.removeListener(_changed);
    super.dispose();
  }

  void _changed() => unawaited(widget.request.onChanged());

  @override
  Widget build(BuildContext context) {
    final s = t.ng.s3.set.subtitleStyle;
    final tokens = NgTokens.of(context);
    final style = t.subtitlingStyling;
    return Material(
      type: MaterialType.transparency,
      child: NgTakeFocus(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 18, 24, 8),
              child: Text(widget.request.title, style: NgKit.text(20, 26, tokens.textPrimary, weight: FontWeight.w700)),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                children: [
                  const Padding(padding: EdgeInsets.fromLTRB(12, 4, 12, 8), child: _Preview()),
                  if (widget.request.presentation != null) widget.request.presentation!,
                  NgPrefSlider(
                    pref: SettingsService.subtitleFontSize,
                    label: s.size,
                    values: _sizes,
                    format: (v) => formatPercent((v * 100 / _defaultFont).round() / 100),
                  ),
                  NgPrefSlider(
                    pref: SettingsService.subtitlePosition,
                    label: s.height,
                    values: _heights,
                    descending: true,
                    format: (v) => v >= 100
                        ? s.heightLow
                        : v <= 50
                        ? s.heightHigh
                        : formatPercent((100 - v) / 100),
                  ),
                  _ColourRow(pref: SettingsService.subtitleTextColor, label: s.colour),
                  NgPrefSwitch(pref: SettingsService.subtitleBold, label: style.bold),
                  NgPrefSwitch(pref: SettingsService.subtitleItalic, label: style.italic),
                  NgPrefChoice<int>(
                    pref: SettingsService.subtitleBorderSize,
                    label: s.outline,
                    options: [
                      (_outlines[0], s.outlineNone),
                      (_outlines[1], s.outlineThin),
                      (_outlines[2], s.outlineMedium),
                      (_outlines[3], s.outlineThick),
                    ],
                  ),
                  _ColourRow(pref: SettingsService.subtitleBorderColor, label: style.borderColor),
                  NgPrefSlider(
                    pref: SettingsService.subtitleBackgroundOpacity,
                    label: s.box,
                    values: _boxes,
                    format: (v) => v == 0 ? s.boxOff : formatPercent(v / 100),
                  ),
                  _ColourRow(pref: SettingsService.subtitleBackgroundColor, label: style.backgroundColor),
                  NgRow(
                    key: const ValueKey('ng-substyle-reset'),
                    label: t.common.reset,
                    onPressed: () => unawaited(widget.request.onReset()),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The in-player style sheet as a side panel: a real overlay (focus trapped inside, Back closes only it), as tall
/// as the screen less 14 dp top and bottom, so the list scrolls instead of running off the bottom.
class NgSubtitleStylePanel extends StatelessWidget {
  const NgSubtitleStylePanel({super.key, required this.child});

  final Widget child;

  static const double width = 460;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) => Align(
      alignment: Alignment.centerRight,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14),
        child: NgSheetSurface(width: width, height: c.maxHeight - 28, child: child),
      ),
    ),
  );
}

class _Preview extends StatelessWidget {
  const _Preview();

  @override
  Widget build(BuildContext context) => const Align(
    alignment: Alignment.centerLeft,
    // The board's wide strip across the pane, the line at its real size against a 1280-wide frame.
    child: ExcludeSemantics(child: SubtitleStylePreview(height: 150, padding: EdgeInsets.zero, fillWidth: true)),
  );
}

/// A colour row: the swatch and a chevron; OK picks one of the preset colours (any other hex stays under More options).
class _ColourRow extends StatelessWidget {
  const _ColourRow({required this.pref, required this.label});

  final Pref<String> pref;
  final String label;

  @override
  Widget build(BuildContext context) => SettingsBuilder(
    prefs: [pref],
    builder: (context) {
      final s = t.ng.s3.set.subtitleStyle;
      final hex = SettingsService.instance.read(pref).toUpperCase();
      return NgRow(
        label: label,
        end: NgRowEnd.custom(
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(color: hexToColor(hex), borderRadius: BorderRadius.circular(6)),
                child: const SizedBox(width: 40, height: 20),
              ),
              const SizedBox(width: 10),
              const NgGlyph('chev', size: 14),
            ],
          ),
        ),
        onPressed: () async {
          final names = [s.colourWhite, s.colourSoftYellow, s.colourSky, s.colourMint, s.colourRose];
          final picked = await showNgChoiceDialog<String>(
            context,
            title: label,
            options: [for (var i = 0; i < _colours.length; i++) (_colours[i], names[i])],
            current: hex,
          );
          if (picked != null && context.mounted) unawaited(ngWritePref(context, pref, picked));
        },
      );
    },
  );
}
