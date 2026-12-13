import 'dart:async';

import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../navigation/profile_navigation_scope.dart';
import '../../core/music/ng_speakers_model.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';
import '../theme/ng_tokens.dart';
import 'ng_speakers_source.dart';

/// Opens the Play on panel (`mus-07`) over the current page. The panel is NG; the device session under it is
/// Keith's (the companion remote: nearby and remembered devices, pairing, moving the music, cast).
Future<void> showNgSpeakers(BuildContext context, {NgSpeakersSource? source}) async {
  // The mini-player sits beside the profile navigator: an overlay pushed from its own context would land on the app
  // navigator, above the providers (the same rule as Keith's picker).
  final profile = ProfileNavigationScope.maybeOf(context);
  final navigator = profile?.navigatorKey.currentState;
  if (profile != null && navigator == null) return;
  final overlayContext = navigator != null && navigator != Navigator.of(context) ? navigator.overlay?.context : context;
  if (overlayContext == null) return;
  final owned = source == null;
  final data = source ?? AppNgSpeakersSource(overlayContext);
  unawaited(data.reload());
  try {
    await showNgOverlay<void>(
      overlayContext,
      name: 'ng-speakers',
      dim: NgKit.sheetDim,
      motion: NgOverlayMotion.fromRight,
      useRootNavigator: navigator == null,
      builder: (_) => NgSpeakersPanel(source: data),
    );
  } finally {
    if (owned && data is ChangeNotifier) (data as ChangeNotifier).dispose();
  }
}

/// The Play on panel: the places the music can play, the chosen one ticked; This TV brings it back.
class NgSpeakersPanel extends StatefulWidget {
  const NgSpeakersPanel({super.key, required this.source});

  final NgSpeakersSource source;

  static const double width = 530;

  @override
  State<NgSpeakersPanel> createState() => _NgSpeakersPanelState();
}

class _NgSpeakersPanelState extends State<NgSpeakersPanel> {
  @override
  void initState() {
    super.initState();
    widget.source.addListener(_changed);
  }

  @override
  void dispose() {
    widget.source.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _forget(NgSpeaker speaker) async {
    final m = t.ng.b11.music;
    final sure = await showNgConfirm(
      context,
      title: m.speakersForgetTitle,
      body: m.speakersForgetBody,
      confirmLabel: t.musicDevices.forget,
      keepLabel: t.common.cancel,
      destructive: true,
    );
    if (sure && mounted) await widget.source.forget(speaker);
  }

  @override
  Widget build(BuildContext context) {
    final m = t.ng.b11.music;
    final tokens = NgTokens.of(context);
    final snap = widget.source.snapshot;
    final rows = <Widget>[
      for (var i = 0; i < snap.speakers.length; i++) _row(snap, snap.speakers[i], first: i == 0),
      if (snap.loading)
        NgRow(
          key: const ValueKey('ng-speakers-searching'),
          label: m.speakersSearching,
          icon: 'cast',
          small: true,
          end: NgRowEnd.spinner(),
          onPressed: null,
        )
      else if (snap.speakers.length <= 1)
        NgRow(
          key: const ValueKey('ng-speakers-none'),
          label: t.companionRemote.pairing.noDevicesFound,
          caption: m.speakersNone,
          icon: 'cast',
          small: true,
          onPressed: null,
        ),
      if (snap.canCast)
        NgRow(
          key: const ValueKey('ng-speakers-cast'),
          label: m.speakersCast,
          icon: 'cast',
          enabled: !snap.busy && snap.canPick,
          onPressed: () => unawaited(widget.source.cast(context)),
        ),
      if (snap.canSync)
        NgRow(
          key: const ValueKey('ng-speakers-sync'),
          label: t.homeLayout.sync,
          icon: 'cast',
          onPressed: () => unawaited(widget.source.sync(context)),
        ),
      NgRow(
        key: const ValueKey('ng-speakers-advanced'),
        label: m.speakersAdvanced,
        caption: m.speakersAdvancedBody,
        icon: 'gear',
        onPressed: () => unawaited(widget.source.advanced(context)),
      ),
    ];
    final note =
        snap.error ??
        (snap.reconnecting ? t.companionRemote.remote.reconnecting : null) ??
        (snap.canPick ? null : m.speakersNothingPlaying);
    return NgSheetFrame(
      title: t.musicDevices.playOn,
      subtitle: m.speakersSub,
      width: NgSpeakersPanel.width,
      hints: [
        ('OK', m.speakersHintPick),
        if (snap.speakers.any((s) => s.canForget)) (m.holdOk, m.speakersHintForget),
        (t.ng.s3.kit.keyBack, t.ng.s3.kit.closes),
      ],
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (note != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
              child: Text(
                note,
                style: NgKit.text(
                  13,
                  18,
                  snap.error != null ? NgKit.error : tokens.textSecondary,
                  weight: FontWeight.w500,
                ),
              ),
            ),
          Expanded(child: NgSheetList(children: rows)),
        ],
      ),
    );
  }

  Widget _row(NgSpeakersSnapshot snap, NgSpeaker speaker, {required bool first}) {
    final m = t.ng.b11.music;
    final detail = speaker.chosen
        ? m.speakersHere
        : speaker.detail ?? (speaker.kind == NgSpeakerKind.nearby ? m.speakersNearby : null);
    return NgRow(
      key: ValueKey('ng-speaker-${speaker.id}'),
      label: speaker.name,
      caption: detail,
      icon: speaker.kind == NgSpeakerKind.thisDevice ? 'tv' : 'vol',
      warn: speaker.warn,
      current: speaker.chosen,
      currentFill: false,
      autofocus: first,
      end: speaker.chosen ? NgRowEnd.radio(true) : null,
      enabled: !snap.busy && (snap.canPick || speaker.chosen),
      onPressed: () => unawaited(widget.source.choose(context, speaker)),
      onMenu: speaker.canForget ? () => unawaited(_forget(speaker)) : null,
    );
  }
}
