import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../navigation/ui_hooks.dart';
import '../kit/ng_buttons.dart';
import 'ng_player_osd.dart' show NgPlayerStrings;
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

/// The pre-play track sheet ([UiHooks.prePlayTracks]): the Audio and Subtitles lists in one panel as in the
/// player's Audio & subtitles sheet, a check on the choice, and Cancel / Play (Done when it only sets the pick) under them. OK on a row only moves
/// the check; Play hands both choices to the page, Cancel and Back hand none. Opens on Play.
Widget? ngPrePlayTracksBuilder(BuildContext context, PrePlayTracksRequest request) =>
    NgPrePlayTracksDialog(request: request);

class NgPrePlayTracksDialog extends StatefulWidget {
  const NgPrePlayTracksDialog({super.key, required this.request});

  final PrePlayTracksRequest request;

  static const double width = 350;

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

  final FocusNode _confirmNode = FocusNode(debugLabel: 'ng-pretracks-confirm');

  /// Down from the very last row lands on Done (the footer's first button), not on whichever button is nearer.
  KeyEventResult _lastRowDown(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.arrowDown) return KeyEventResult.ignored;
    final all = [..._audioNodes, ..._subtitleNodes];
    if (all.isEmpty || FocusManager.instance.primaryFocus != all.last) return KeyEventResult.ignored;
    _confirmNode.requestFocus();
    return KeyEventResult.handled;
  }

  @override
  void dispose() {
    _confirmNode.dispose();
    for (final node in [..._audioNodes, ..._subtitleNodes]) {
      node.dispose();
    }
    super.dispose();
  }

  Widget _rows(
    List<PrePlayTrackOption> options,
    List<FocusNode> nodes,
    int chosen,
    ValueChanged<int> pick,
    bool audio,
  ) {
    return Column(
      children: [
        for (var i = 0; i < options.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: NgRow(
              key: ValueKey('ng-pretracks-${audio ? 'audio' : 'sub'}-$i'),
              label: options[i].label,
              current: i == chosen,
              currentFill: i == chosen,
              focusNode: nodes[i],
              // Opens on the row that is chosen now (the audio one), never on the footer.
              autofocus: audio && i == chosen,
              end: i == chosen ? NgRowEnd.check() : null,
              onPressed: () => pick(i),
            ),
          ),
      ],
    );
  }

  /// The S5 sheet (sheet-1080): a right-hand panel with the title and the film, the Audio and Subtitles groups in
  /// one list (Up / Down walk it all), the choice checked, and Done (or Play) with Cancel under a hairline.
  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final request = widget.request;
    const hairline = ColoredBox(color: Color(0x12FFFFFF), child: SizedBox(height: 1));
    return Align(
      alignment: Alignment.centerRight,
      child: NgSheetSurface(
        width: NgPrePlayTracksDialog.width,
        height: double.infinity,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 24, 22, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NgPanelTitle(
                    request.chooseOnly ? NgPlayerStrings.audioAndSubtitles : t.videoControls.trackSelectionTitle,
                    size: 17.5,
                    lineHeight: 22,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    request.title,
                    maxLines: 1,
                    softWrap: false,
                    overflow: TextOverflow.ellipsis,
                    style: NgKit.text(10.6, 14, tokens.textTertiary, weight: FontWeight.w500),
                  ),
                ],
              ),
            ),
            hairline,
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
                child: Focus(
                  canRequestFocus: false,
                  skipTraversal: true,
                  onKeyEvent: _lastRowDown,
                  child: NgSheetList(
                    fadeColor: const Color(0xFF0F1218),
                    initialOffset: 0,
                    gap: 0,
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 0, 0, 4),
                        child: NgGroupLabel(t.ng.s3c.player.panels.audio),
                      ),
                      _rows(request.audio, _audioNodes, _audio, (i) => setState(() => _audio = i), true),
                      const SizedBox(height: 16),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(8, 0, 0, 4),
                        child: NgGroupLabel(t.ng.s3c.player.panels.subtitles),
                      ),
                      _rows(request.subtitles, _subtitleNodes, _subtitle, (i) => setState(() => _subtitle = i), false),
                    ],
                  ),
                ),
              ),
            ),
            hairline,
            Padding(
              padding: const EdgeInsets.fromLTRB(22, 14, 22, 18),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  NgPill(
                    key: const ValueKey('ng-pretracks-confirm'),
                    focusNode: _confirmNode,
                    label: request.chooseOnly ? t.ng.done : t.common.play,
                    icon: request.chooseOnly ? 'check' : 'play',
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
