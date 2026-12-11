import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';
import '../theme/ng_tokens.dart';

/// One row of the Version or the Quality column.
class NgVersionQualityOption {
  const NgVersionQualityOption({required this.label, this.detail, this.selected = false, this.enabled = true});

  final String label;

  /// The estimated size of the file at this quality ("about 1.2 GB").
  final String? detail;
  final bool selected;
  final bool enabled;
}

/// What the picker offers, read off the player by the adapter (his versions, his presets, his size estimates).
/// An empty column is not drawn; with both the sheet is two columns wide.
class NgVersionQualityConfig {
  const NgVersionQualityConfig({
    required this.title,
    required this.versions,
    required this.qualities,
    required this.onVersion,
    required this.onQuality,
  });

  final String title;
  final List<NgVersionQualityOption> versions;
  final List<NgVersionQualityOption> qualities;
  final ValueChanged<int> onVersion;
  final ValueChanged<int> onQuality;
}

Future<void> showNgVersionQualitySheet(BuildContext context, {required NgVersionQualityConfig config}) =>
    showNgOverlay<void>(
      context,
      name: 'ng-player-version-quality',
      dim: NgKit.sheetDim,
      motion: NgOverlayMotion.fromRight,
      builder: (_) => NgVersionQualitySheet(config: config),
    );

/// The player's Version and Quality picker (ply sheets, side panel): versions on the left, quality presets on the
/// right when the server can transcode; a single column fills the panel. OK picks and closes; Back closes.
class NgVersionQualitySheet extends StatelessWidget {
  const NgVersionQualitySheet({super.key, required this.config});

  final NgVersionQualityConfig config;

  static const double narrow = 340;
  static const double wide = 500;

  void _pick(BuildContext context, ValueChanged<int> pick, int index) {
    Navigator.of(context).pop();
    pick(index);
  }

  Widget _column(BuildContext context, List<NgVersionQualityOption> options, ValueChanged<int> pick, {String? header}) {
    final tokens = NgTokens.of(context);
    final start = options.indexWhere((o) => o.selected);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (header != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 0, 6),
            child: Text(header, style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w700)),
          ),
        Expanded(
          child: FocusTraversalGroup(
            policy: OrderedTraversalPolicy(),
            child: NgSheetList(
              children: [
                for (var i = 0; i < options.length; i++)
                  NgChoiceRow(
                    key: ValueKey('ng-vq-$header-$i'),
                    label: options[i].label,
                    caption: options[i].detail,
                    chosen: options[i].selected,
                    small: false,
                    enabled: options[i].enabled,
                    autofocus: i == (start < 0 ? 0 : start),
                    onPressed: options[i].enabled ? () => _pick(context, pick, i) : null,
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final both = config.versions.length > 1 && config.qualities.isNotEmpty;
    final versionsOnly = config.versions.length > 1 && config.qualities.isEmpty;
    final Widget body;
    if (both) {
      body = Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: _column(context, config.versions, config.onVersion, header: t.videoControls.versionColumnHeader),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _column(context, config.qualities, config.onQuality, header: t.videoControls.qualityColumnHeader),
          ),
        ],
      );
    } else if (versionsOnly) {
      body = _column(context, config.versions, config.onVersion);
    } else {
      body = _column(context, config.qualities, config.onQuality);
    }
    return NgSheetFrame(title: config.title, width: both ? wide : narrow, child: body);
  }
}
