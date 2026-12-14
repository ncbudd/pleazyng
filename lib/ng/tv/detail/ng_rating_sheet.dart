import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../navigation/tv_screen_hooks.dart';
import '../../../providers/trackers_provider.dart';
import '../../../services/music/music_experience.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';
import '../kit/ng_glyph.dart';

/// His bottom sheets as the NG right-hand sheet: the builder's widget (an NG body such as [NgRatingSheet]) in a
/// root-navigator overlay, closed with Back.
Future<void>? ngPresentSheet(BuildContext context, WidgetBuilder builder) {
  // The overlay lives in the ROOT navigator, above the profile session's providers: carry the ones his sheet bodies
  // read (the rating sheet watches TrackersProvider and reads MusicExperience) from the opening screen.
  final trackers = context.read<TrackersProvider?>();
  final music = context.read<MusicExperience?>();
  return showNgOverlay<void>(
    context,
    name: 'ng-sheet',
    dim: NgKit.sheetDim,
    motion: NgOverlayMotion.fromRight,
    builder: (sheetContext) {
      Widget body = Builder(builder: builder);
      if (music != null) body = ChangeNotifierProvider<MusicExperience>.value(value: music, child: body);
      if (trackers != null) body = ChangeNotifierProvider<TrackersProvider>.value(value: trackers, child: body);
      return body;
    },
  );
}

/// His `RatingBottomSheet` body as an NG sheet: one row per rating target (the server's stars or favourite, each
/// connected tracker's stars). Left and Right on a row change the value by one half star (favourite off or on); the
/// change saves itself a moment later, OK saves at once. Every row keeps its backend mark, its subtitle and its
/// saved or error state.
Widget? ngRatingSheet(BuildContext context, TvRatingRequest request) => NgRatingSheet(request: request);

class NgRatingSheet extends StatelessWidget {
  const NgRatingSheet({super.key, required this.request});

  final TvRatingRequest request;

  @override
  Widget build(BuildContext context) {
    return NgSheetFrame(
      title: request.title,
      hints: ngBackCloses(),
      child: NgSheetList(
        children: [
          for (var i = 0; i < request.rows.length; i++) _RatingRow(row: request.rows[i], autofocus: i == 0),
          if (request.rows.isEmpty || request.rows.every((r) => r.id == 'server'))
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 0),
              child: Text(request.emptyNote, style: NgKit.text(13, 18, const Color(0x99F5F7FA))),
            ),
        ],
      ),
    );
  }
}

class _RatingRow extends StatelessWidget {
  const _RatingRow({required this.row, required this.autofocus});

  final TvRatingRow row;
  final bool autofocus;

  @override
  Widget build(BuildContext context) {
    final status = row.statusError ? row.status : null;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (node, event) {
        if (!row.enabled || event is KeyUpEvent) return KeyEventResult.ignored;
        if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
          row.onDecrease();
          return KeyEventResult.handled;
        }
        if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
          row.onIncrease();
          return KeyEventResult.handled;
        }
        return KeyEventResult.ignored;
      },
      child: NgRow(
        key: ValueKey('ng-rating-${row.id}'),
        label: row.title,
        caption: status ?? row.subtitle,
        warn: row.statusError,
        leading: row.leading == null ? null : SizedBox(width: 24, height: 24, child: Center(child: row.leading)),
        autofocus: autofocus,
        end: NgRowEnd.custom(_End(row: row)),
        onPressed: row.enabled ? row.onSubmit : null,
      ),
    );
  }
}

class _End extends StatelessWidget {
  const _End({required this.row});

  final TvRatingRow row;

  @override
  Widget build(BuildContext context) {
    const apricot = Color(0xFFF5F7FA);
    const faint = Color(0x40F5F7FA);
    final Widget control;
    if (row.favorite != null) {
      final on = row.favorite!;
      control = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          NgGlyph('heart', size: 18, color: on ? apricot : faint, strokeWidth: 2),
          const SizedBox(width: 6),
          Text(
            on ? t.rateSheet.favorited : t.rateSheet.favorite,
            style: NgKit.text(13, 18, on ? apricot : const Color(0x99F5F7FA), weight: FontWeight.w600),
          ),
        ],
      );
    } else {
      final units = row.units ?? 0;
      control = Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 5; i++)
            Padding(
              padding: const EdgeInsets.only(left: 3),
              child: _Star(fill: units >= (i + 1) * 2 ? 1 : (units == (i + 1) * 2 - 1 ? 0.5 : 0)),
            ),
        ],
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        control,
        const SizedBox(width: 10),
        SizedBox(
          width: 18,
          height: 18,
          child: row.loading
              ? NgRowEnd.spinner()
              : (row.status != null && !row.statusError ? NgRowEnd.check() : const SizedBox.shrink()),
        ),
      ],
    );
  }
}

class _Star extends StatelessWidget {
  const _Star({required this.fill});

  final double fill;

  @override
  Widget build(BuildContext context) {
    const apricot = Color(0xFFF5F7FA);
    const faint = Color(0x40F5F7FA);
    return SizedBox(
      width: 20,
      height: 20,
      child: Stack(
        children: [
          const NgGlyph('star', size: 20, color: faint, strokeWidth: 2),
          if (fill > 0)
            ClipRect(
              clipper: _HalfClip(fill),
              child: const NgGlyph('star', size: 20, color: apricot, strokeWidth: 2, filled: true),
            ),
        ],
      ),
    );
  }
}

class _HalfClip extends CustomClipper<Rect> {
  const _HalfClip(this.fraction);

  final double fraction;

  @override
  Rect getClip(Size size) => Rect.fromLTWH(0, 0, size.width * fraction, size.height);

  @override
  bool shouldReclip(covariant _HalfClip oldClipper) => oldClipper.fraction != fraction;
}
