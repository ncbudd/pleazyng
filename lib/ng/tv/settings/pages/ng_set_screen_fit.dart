import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../i18n/strings.g.dart';
import '../../../../services/settings_service.dart';
import '../../../../widgets/projector_viewport.dart';
import '../../kit/ng_buttons.dart';
import '../../kit/ng_glyph.dart';
import '../../kit/ng_headers.dart';
import '../../kit/ng_overlays.dart';
import '../../kit/ng_rows.dart';
import '../../theme/ng_tokens.dart';

/// Fit the picture to this screen (set-13): the whole screen, an apricot frame that follows the four saved insets
/// (Keith's [SettingsService.projectorInsets], per-mille of the screen, 0.2% a step) and a card with one stepper per
/// side. A change applies at once; Back inside a stepper undoes it, Back outside leaves.
Future<void> showNgScreenFit(BuildContext context) =>
    showNgOverlay<void>(context, name: 'screen-fit', dim: const Color(0xFF0A0A0A), builder: (_) => const NgScreenFit());

class NgScreenFit extends StatefulWidget {
  const NgScreenFit({super.key});

  @override
  State<NgScreenFit> createState() => _NgScreenFitState();
}

class _NgScreenFitState extends State<NgScreenFit> {
  /// Left, top, right, bottom (Keith's order).
  late List<int> _insets = projectorInsets(SettingsService.instance.read(SettingsService.projectorInsets));

  @override
  void initState() {
    super.initState();
    setProjectorCalibrating(true);
  }

  @override
  void dispose() {
    setProjectorCalibrating(false);
    super.dispose();
  }

  void _set(int side, int value) {
    setState(() => _insets = [..._insets]..[side] = value.clamp(0, 250));
    unawaited(SettingsService.instance.write(SettingsService.projectorInsets, [for (final v in _insets) v.toString()]));
  }

  void _startOver() {
    setState(() => _insets = [0, 0, 0, 0]);
    unawaited(SettingsService.instance.write(SettingsService.projectorInsets, ['0', '0', '0', '0']));
  }

  @override
  Widget build(BuildContext context) {
    final f = t.ng.s3.set.screenFit;
    final tokens = NgTokens.of(context);
    final side = [f.left, f.top, f.right, f.bottom];
    Widget stepper(int i) => SizedBox(
      width: 190,
      child: NgStepperRow(
        label: side[i],
        autofocus: i == 1,
        index: _insets[i] ~/ 2,
        count: 126,
        onChanged: (v) => _set(i, v * 2),
        valueLabel: (v) => '${(v * 2 / 10).toStringAsFixed(1)}%',
      ),
    );
    return ColoredBox(
      color: const Color(0xFF0A0A0A),
      child: LayoutBuilder(
        builder: (context, box) {
          final pad = EdgeInsets.fromLTRB(
            box.maxWidth * _insets[0] / 1000,
            box.maxHeight * _insets[1] / 1000,
            box.maxWidth * _insets[2] / 1000,
            box.maxHeight * _insets[3] / 1000,
          );
          return Stack(
            children: [
              Positioned.fill(
                child: Padding(
                  padding: pad,
                  child: IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(border: Border.all(color: tokens.accent, width: 1.5)),
                      child: Stack(
                        children: [
                          Align(alignment: Alignment.topCenter, child: _Arrow('up', tokens.accent)),
                          Align(alignment: Alignment.bottomCenter, child: _Arrow('down', tokens.accent)),
                          Align(alignment: Alignment.centerLeft, child: _Arrow('left', tokens.accent)),
                          Align(alignment: Alignment.centerRight, child: _Arrow('chev', tokens.accent)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Center(
                child: NgDialogCard(
                  title: f.title,
                  body: f.help,
                  width: 440,
                  content: Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(children: [stepper(1), const SizedBox(width: 12), stepper(3)]),
                        const SizedBox(height: 4),
                        Row(children: [stepper(0), const SizedBox(width: 12), stepper(2)]),
                        const SizedBox(height: 12),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            NgKeyHints([(t.ng.s3.kit.keyOk, f.keep), (t.ng.s3.kit.keyBack, f.undoAndLeave)]),
                            const Spacer(),
                            NgPill(label: f.startOver, small: true, onPressed: _startOver),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _Arrow extends StatelessWidget {
  const _Arrow(this.glyph, this.color);

  final String glyph;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(8),
    child: glyph == 'chev'
        ? NgGlyph('chev', size: 18, color: color, strokeWidth: 2.4)
        : NgGlyph(glyph, size: 18, color: color, strokeWidth: 2.4),
  );
}
