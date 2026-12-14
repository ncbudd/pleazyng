import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../i18n/locale_preferences.dart';
import '../../../i18n/strings.g.dart';
import '../../../models/livetv_channel.dart';
import '../../../models/livetv_hub_result.dart';
import '../../../utils/live_tv_matching.dart';
import '../../../utils/media_image_helper.dart' show ImageType;
import '../../core/livetv/ng_livetv_model.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_pressable.dart';
import '../parts/ng_art.dart';
import '../theme/ng_obsidian.dart';
import '../theme/ng_tokens.dart';
import '../kit/ng_look_ahead.dart';

/// The On now tab of `liv-02`: one row of landscape cards per hub the server offers (Shows on now, Films on now,
/// ...), each with a progress line for what is airing and "channel, minutes left" or "starts at" under the title.
/// OK on a card does what Keith's What's On did: watch it if it is on, the show's schedule for a show, otherwise
/// the programme sheet; Hold OK always opens the sheet.
class NgOnNow extends StatefulWidget {
  const NgOnNow({
    super.key,
    required this.source,
    required this.channels,
    required this.onOpen,
    required this.onSheet,
    required this.onUp,
    this.firstNode,
  });

  final NgOnNowSource source;
  final List<LiveTvChannel> channels;
  final void Function(LiveTvHubEntry entry) onOpen;
  final void Function(LiveTvHubEntry entry) onSheet;
  final VoidCallback onUp;
  final FocusNode? firstNode;

  @override
  State<NgOnNow> createState() => NgOnNowState();
}

class NgOnNowState extends State<NgOnNow> {
  Timer? _refresh;
  final FocusScopeNode _scope = FocusScopeNode(debugLabel: 'ltv-on-now');

  @override
  void initState() {
    super.initState();
    widget.source.addListener(_changed);
    unawaited(widget.source.load());
    // Keith refreshed What's On every minute while it was showing.
    _refresh = Timer.periodic(const Duration(seconds: 60), (_) => unawaited(widget.source.load()));
  }

  @override
  void dispose() {
    widget.source.removeListener(_changed);
    _refresh?.cancel();
    _scope.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  void focusFirst() => _scope.requestFocus();

  LiveTvChannel? _channelFor(LiveTvHubEntry e) =>
      widget.channels.where((c) => liveTvProgramMatchesChannel(e.program, c)).firstOrNull;

  String _caption(LiveTvHubEntry e) {
    final d = t.ng.b7.livetv;
    final channel = _channelFor(e);
    final label = channel == null
        ? null
        : [if (channel.number != null && channel.number!.isNotEmpty) channel.number, channel.displayName].join(' ');
    final p = e.program;
    final now = ngLtvClock().millisecondsSinceEpoch ~/ 1000;
    String? when;
    final airing = p.beginsAt != null && p.endsAt != null && now >= p.beginsAt! && now < p.endsAt!;
    if (airing) {
      final mins = ((p.endsAt! - now) / 60).ceil();
      when = mins >= 60 ? d.hourMinLeft(h: mins ~/ 60, m: (mins % 60).toString().padLeft(2, '0')) : d.minLeft(n: mins);
    } else if (p.startTime != null) {
      when = d.startsAt(time: DateFormat.jm(LocalePreferences.formattingLocaleName).format(p.startTime!));
    }
    return [?label, ?when].join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final hubs = widget.source.hubs.where((h) => h.entries.isNotEmpty).toList();
    if (widget.source.loading) return const SizedBox.shrink();
    if (hubs.isEmpty) {
      return Padding(
        padding: const EdgeInsets.only(top: 40),
        child: Text(t.liveTv.noPrograms, style: NgKit.text(14, 20, tokens.textSecondary, weight: FontWeight.w500)),
      );
    }
    return FocusScope(
      node: _scope,
      child: ListView.builder(
        padding: const EdgeInsets.only(top: 6, bottom: 30),
        clipBehavior: Clip.none,
        itemCount: hubs.length,
        itemBuilder: (context, i) => _hub(tokens, hubs[i], first: i == 0),
      ),
    );
  }

  Widget _hub(NgTokens tokens, NgOnNowHub hub, {required bool first}) {
    final size = tokens.landscapeSize;
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          NgRowTitle(hub.title),
          const SizedBox(height: 10),
          SizedBox(
            height: size.height + 50,
            child: NgLookAhead(
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                clipBehavior: Clip.none,
                // The first card clears the rail (B37 lead inset).
                padding: const EdgeInsets.only(left: NgObsidian.leadInset),
                itemCount: hub.entries.length,
                separatorBuilder: (_, _) => SizedBox(width: tokens.cardGap),
                itemBuilder: (context, i) =>
                    _card(tokens, hub.entries[i], size, autofocus: false, up: first ? widget.onUp : null),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(NgTokens tokens, LiveTvHubEntry e, Size size, {required bool autofocus, VoidCallback? up}) {
    final p = e.program;
    final art = p.art ?? e.metadata.artPath ?? e.metadata.thumbPath;
    return NgPressable(
      autofocus: autofocus,
      onPressed: () => widget.onOpen(e),
      onLongPress: () => widget.onSheet(e),
      onFocusChange: (focused) {
        if (focused) Scrollable.ensureVisible(context, alignment: 0.5, duration: tokens.focusMove);
      },
      onKeyEvent: up == null
          ? null
          : (node, event) {
              if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowUp) {
                up();
                return KeyEventResult.handled;
              }
              return KeyEventResult.ignored;
            },
      builder: (context, state) {
        final hot = state.ringed;
        return SizedBox(
          width: size.width,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: size.width,
                height: size.height,
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: ShapeDecoration(
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(tokens.landscapeRadius),
                      side: hot ? BorderSide(color: tokens.accent, width: 2.5) : BorderSide.none,
                    ),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(tokens.landscapeRadius),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        ColoredBox(color: tokens.restFill),
                        NgArt(
                          path: art,
                          serverId: e.metadata.serverId,
                          width: size.width,
                          height: size.height,
                          type: ImageType.art,
                        ),
                        if (p.isCurrentlyAiring)
                          Positioned(
                            left: 10,
                            right: 10,
                            bottom: 8,
                            child: NgBar(fraction: p.progress.clamp(0.0, 1.0)),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                e.metadata.displayTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NgKit.text(
                  14,
                  18,
                  hot ? tokens.textPrimary : tokens.textBody,
                  weight: hot ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
              Text(
                _caption(e),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: NgKit.text(12, 16, tokens.textTertiary, weight: FontWeight.w500),
              ),
            ],
          ),
        );
      },
    );
  }
}
