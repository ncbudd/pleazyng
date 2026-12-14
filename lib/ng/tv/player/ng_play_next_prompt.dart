import 'dart:ui' show ImageFilter;

import 'package:flutter/widgets.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_item_types.dart';
import '../../../navigation/ui_hooks.dart';
import '../../../services/settings_service.dart';
import '../../../utils/media_image_helper.dart';
import '../parts/ng_art.dart';
import '../../core/player/ng_player_model.dart';
import 'ng_player_panels.dart';

/// The Play next prompt of the player, drawn as the NG Up Next card ([UiHooks.playNextPrompt]). The player screen
/// keeps everything that matters: the countdown and its timer, the focus nodes, Cancel and Play next, and Back
/// (which leaves the player, as it always did). This only chooses what the card looks like.
///
/// The countdown bar runs out over the length the viewer set (Settings > Playback > Play next countdown); with
/// auto-play off there is no countdown and the pill just says "Play next".
Widget? ngPlayNextPromptBuilder(BuildContext context, PlayNextPromptRequest request) {
  final episode = request.nextEpisode;
  return ValueListenableBuilder<int>(
    valueListenable: request.countdown,
    builder: (context, seconds, _) {
      final counting = seconds > 0;
      return NgUpNextCard(
        upNext: NgUpNext(
          heading: ngPlayNextHeading(episode),
          title: episode.title ?? '',
          length: (episode.durationMs ?? 0) > 0 ? Duration(milliseconds: episode.durationMs!) : null,
          stillPath: episode.thumbPath,
          secondsLeft: seconds,
          totalSeconds: request.totalSeconds,
        ),
        onPlay: request.onPlayNext,
        onDismiss: request.onCancel,
        playFocusNode: request.playFocusNode,
        dismissFocusNode: request.cancelFocusNode,
        backDismisses: false,
        playLabel: counting ? null : t.ng.s3c.player.panels.playNext,
        image: (context, path) => _still(context, episode, path),
      );
    },
  );
}

/// "Next episode · S2 E5".
String ngPlayNextHeading(MediaItem episode) {
  final season = episode.parentIndex;
  final number = episode.index;
  final label = t.ng.nextEpisode;
  return season != null && number != null ? '$label · S$season E$number' : label;
}

Widget _still(BuildContext context, MediaItem episode, String path) {
  final art = NgArt(path: path, serverId: episode.serverId, width: 176, height: 99, type: ImageType.thumb);
  // The next episode is unwatched by definition: hide-spoilers viewers get the blurred still, as in the queue.
  final hide =
      (SettingsService.instanceOrNull?.read(SettingsService.hideSpoilers) ?? false) && episode.shouldHideSpoiler;
  if (!hide) return art;
  return ClipRect(
    child: RepaintBoundary(
      child: ImageFiltered(imageFilter: ImageFilter.blur(sigmaX: 12, sigmaY: 12), child: art),
    ),
  );
}
