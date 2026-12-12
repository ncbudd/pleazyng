import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../navigation/ui_hooks.dart';
import '../kit/ng_buttons.dart';
import 'ng_player_osd.dart' show NgPlayerStrings;
import '../kit/ng_glyph.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_progress.dart';
import '../kit/ng_rows.dart';
import '../theme/ng_tokens.dart';

/// The player's own prompts and dialogs, drawn in NG. The player screen (and the details page) keep every
/// decision: timers, focus nodes, what each choice does and returns. These only choose what they look like.

// ---------------------------------------------------------------------------------------------------------------
// 1. Still watching (13.10)
// ---------------------------------------------------------------------------------------------------------------

/// The Still watching prompt ([UiHooks.stillWatchingPrompt]): a calm card in the middle of the film under a light
/// dim. "Keep watching" is first and takes focus; "Stop" pauses. The line under the title counts down to the
/// pause, with a thin bar that runs out over the same 30 seconds.
Widget? ngStillWatchingPromptBuilder(BuildContext context, StillWatchingPromptRequest request) =>
    NgStillWatchingCard(request: request);

class NgStillWatchingCard extends StatelessWidget {
  const NgStillWatchingCard({super.key, required this.request});

  final StillWatchingPromptRequest request;

  static const double width = 400;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final card = NgSurfaceBox(
      over: NgSurfaceOver.video,
      width: width,
      padding: const EdgeInsets.fromLTRB(32, 28, 32, 26),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            t.videoControls.stillWatching,
            textAlign: TextAlign.center,
            style: NgKit.text(22, 28, tokens.textPrimary, weight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          ValueListenableBuilder<int>(
            valueListenable: request.countdown,
            builder: (context, seconds, _) {
              final left = seconds < 0 ? 0 : seconds;
              final total = request.totalSeconds <= 0 ? 1 : request.totalSeconds;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    t.videoControls.pausingIn(seconds: '$left'),
                    textAlign: TextAlign.center,
                    style: NgKit.text(14, 20, tokens.textBody, tabular: true),
                  ),
                  const SizedBox(height: 14),
                  NgBar(fraction: left / total, height: 3),
                ],
              );
            },
          ),
          const SizedBox(height: 22),
          // Keith's focus nodes: his Continue node is the first pill, his Pause node the second.
          NgPillRow(
            inset: 0,
            blockVertical: true,
            children: [
              NgPill(
                label: t.ng.s3c.player.prompts.keepWatching,
                focusNode: request.continueFocusNode,
                onPressed: request.onContinue,
              ),
              NgPill(
                label: t.ng.s3c.player.prompts.stop,
                focusNode: request.pauseFocusNode,
                onPressed: request.onPause,
              ),
            ],
          ),
        ],
      ),
    );
    // Fades in over 160 ms (TV-SPEC §15); at once when motion is frozen or reduced.
    return Stack(
      fit: StackFit.expand,
      children: [
        const IgnorePointer(child: ColoredBox(color: NgKit.sheetDim)),
        Center(
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: NgKit.debugFreezeMotion || reduce ? Duration.zero : const Duration(milliseconds: 160),
            builder: (context, value, child) => Opacity(opacity: value, child: child),
            child: card,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------
// 2. Missing episode (13.12)
// ---------------------------------------------------------------------------------------------------------------

/// The "episode N is missing" dialog ([UiHooks.missingEpisodeDialog]): a dialog card (dlg-01 style) with the safe
/// choice first and focused. Play copy shows only when the player found the episode on another server.
Widget? ngMissingEpisodeDialogBuilder(BuildContext context, MissingEpisodeDialogRequest request) =>
    NgMissingEpisodeDialog(request: request);

class NgMissingEpisodeDialog extends StatelessWidget {
  const NgMissingEpisodeDialog({super.key, required this.request});

  final MissingEpisodeDialogRequest request;

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    return Center(
      child: FutureBuilder<MediaItem?>(
        future: request.copy,
        builder: (context, snapshot) {
          final searching = snapshot.connectionState != ConnectionState.done;
          final copy = snapshot.data;
          final laterNumber = request.next.index;
          // The choices stack: "Play episode 4 from <server>" is too long to sit beside the others.
          return NgDialogCard(
            title: t.livingRoom.missing(episode: request.missing),
            width: 460,
            content: Padding(
              padding: const EdgeInsets.only(top: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (searching) ...[
                    Text(t.ng.s3c.player.prompts.lookingForCopy, style: NgKit.text(14, 20, tokens.textBody)),
                    const SizedBox(height: 10),
                    const NgIndeterminateBar(),
                    const SizedBox(height: 16),
                  ],
                  Padding(
                    padding: const EdgeInsets.only(left: 3),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        NgPill(label: t.common.cancel, autofocus: true, onPressed: request.onCancel),
                        if (copy != null) ...[
                          const SizedBox(height: 10),
                          NgPill(
                            label: t.livingRoom.playCopy(
                              episode: request.missing,
                              server: copy.libraryTitle ?? copy.serverName ?? copy.serverId ?? '',
                            ),
                            onPressed: () => request.onPlayCopy(copy),
                          ),
                        ],
                        if (laterNumber != null) ...[
                          const SizedBox(height: 10),
                          NgPill(
                            label: t.livingRoom.playLater(episode: laterNumber),
                            onPressed: request.onPlayLater,
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------------------------
// 3. Choose tracks before playback
// ---------------------------------------------------------------------------------------------------------------

/// The pre-play track dialog ([UiHooks.prePlayTracks]): the Audio and Subtitles lists side by side as in the
/// player's Audio & subtitles sheet, a check on the choice, and Cancel / Play (Done when it only sets the pick) under them. OK on a row only moves
/// the check; Play hands both choices to the page, Cancel and Back hand none. Opens on Play.
Widget? ngPrePlayTracksBuilder(BuildContext context, PrePlayTracksRequest request) =>
    NgPrePlayTracksDialog(request: request);

class NgPrePlayTracksDialog extends StatefulWidget {
  const NgPrePlayTracksDialog({super.key, required this.request});

  final PrePlayTracksRequest request;

  static const double width = 540;

  /// Rows that show before a list scrolls.
  static const int visibleRows = 5;

  @override
  State<NgPrePlayTracksDialog> createState() => _NgPrePlayTracksDialogState();
}

class _NgPrePlayTracksDialogState extends State<NgPrePlayTracksDialog> {
  late int _audio = widget.request.initialAudio.clamp(0, widget.request.audio.length - 1).toInt();
  late int _subtitle = widget.request.initialSubtitle.clamp(0, widget.request.subtitles.length - 1).toInt();
  late final List<FocusNode> _audioNodes = [
    for (var i = 0; i < widget.request.audio.length; i++) FocusNode(debugLabel: 'ng-pretracks-audio-$i'),
  ];
  late final List<FocusNode> _subtitleNodes = [
    for (var i = 0; i < widget.request.subtitles.length; i++) FocusNode(debugLabel: 'ng-pretracks-sub-$i'),
  ];

  @override
  void dispose() {
    for (final node in [..._audioNodes, ..._subtitleNodes]) {
      node.dispose();
    }
    super.dispose();
  }

  /// Left / Right inside a list goes across to the other list's chosen row; at the outer edge nothing moves.
  KeyEventResult _across(KeyEvent event, {required bool audioColumn}) {
    final key = event.logicalKey;
    final across = audioColumn ? key == LogicalKeyboardKey.arrowRight : key == LogicalKeyboardKey.arrowLeft;
    final edge = audioColumn ? key == LogicalKeyboardKey.arrowLeft : key == LogicalKeyboardKey.arrowRight;
    if (!across && !edge) return KeyEventResult.ignored;
    if (across && event is KeyDownEvent) {
      final nodes = audioColumn ? _subtitleNodes : _audioNodes;
      final chosen = audioColumn ? _subtitle : _audio;
      if (nodes.isNotEmpty) (nodes[chosen].canRequestFocus ? nodes[chosen] : nodes.first).requestFocus();
    }
    return KeyEventResult.handled;
  }

  Widget _list(
    List<PrePlayTrackOption> options,
    List<FocusNode> nodes,
    int chosen,
    ValueChanged<int> pick,
    bool audioColumn,
  ) {
    final tokens = NgTokens.of(context);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: (_, event) => _across(event, audioColumn: audioColumn),
      child: NgSheetList(
        fadeColor: NgKit.dialogSurface,
        initialOffset: chosen > NgPrePlayTracksDialog.visibleRows - 1 ? (chosen - 1) * 36.0 : 0,
        children: [
          for (var i = 0; i < options.length; i++)
            NgRow(
              key: ValueKey('ng-pretracks-${audioColumn ? 'audio' : 'sub'}-$i'),
              label: options[i].label,
              small: true,
              current: i == chosen,
              currentFill: false,
              focusNode: nodes[i],
              leading: SizedBox.square(
                dimension: 16,
                child: i == chosen ? NgGlyph('check', size: 16, color: tokens.accent, strokeWidth: 2.4) : null,
              ),
              onPressed: () => pick(i),
            ),
        ],
      ),
    );
  }

  /// As many rows as the longer list has, up to [NgPrePlayTracksDialog.visibleRows] (then it scrolls).
  int get _listRows {
    final longest = widget.request.audio.length > widget.request.subtitles.length
        ? widget.request.audio.length
        : widget.request.subtitles.length;
    return longest.clamp(1, NgPrePlayTracksDialog.visibleRows).toInt();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final request = widget.request;
    return Center(
      child: NgSurfaceBox(
        liquid: true,
        width: NgPrePlayTracksDialog.width,
        padding: const EdgeInsets.fromLTRB(12, 22, 12, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: NgPanelTitle(request.chooseOnly ? NgPlayerStrings.audioAndSubtitles : t.videoControls.trackSelectionTitle),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
              child: Text(
                request.title,
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
                style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w500),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: NgGroupLabel(t.ng.s3c.player.panels.audio),
                  ),
                ),
                const SizedBox(width: 20),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 12),
                    child: NgGroupLabel(t.ng.s3c.player.panels.subtitles),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 5),
            SizedBox(
              height: _listRows * 36.0 - 2,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(child: _list(request.audio, _audioNodes, _audio, (i) => setState(() => _audio = i), true)),
                  const SizedBox(width: 20),
                  Expanded(
                    child: _list(
                      request.subtitles,
                      _subtitleNodes,
                      _subtitle,
                      (i) => setState(() => _subtitle = i),
                      false,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            Padding(
              padding: const EdgeInsets.only(left: 15),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  NgPill(
                    key: const ValueKey('ng-pretracks-confirm'),
                    label: request.chooseOnly ? t.ng.done : t.common.play,
                    icon: request.chooseOnly ? 'check' : 'play',
                    autofocus: true,
                    platinum: request.chooseOnly,
                    onPressed: () => request.onPlay(_audio, _subtitle),
                  ),
                  const SizedBox(width: ngPillGap),
                  NgPill(label: t.common.cancel, onPressed: request.onCancel),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
