import 'package:flutter/widgets.dart';

/// Where a speaker in the Play on list comes from.
enum NgSpeakerKind { thisDevice, paired, nearby, remembered }

@immutable
class NgSpeaker {
  const NgSpeaker({
    required this.id,
    required this.name,
    required this.kind,
    this.detail,
    this.chosen = false,
    this.warn = false,
  });

  /// Stable id (a host key, `this` or `paired`).
  final String id;
  final String name;
  final NgSpeakerKind kind;

  /// "Android TV", "Linux"... or null.
  final String? detail;

  /// The music plays here now.
  final bool chosen;

  /// The device is known but not answering (a remembered one that is out of reach is not marked: the app cannot tell).
  final bool warn;

  /// Remembered devices can be forgotten.
  bool get canForget => kind == NgSpeakerKind.remembered || kind == NgSpeakerKind.nearby;
}

@immutable
class NgSpeakersSnapshot {
  const NgSpeakersSnapshot({
    this.speakers = const [],
    this.loading = true,
    this.busy = false,
    this.error,
    this.reconnecting = false,
    this.canCast = false,
    this.canSync = false,
    this.canPick = true,
  });

  final List<NgSpeaker> speakers;
  final bool loading;

  /// A move is under way: the rows wait.
  final bool busy;

  /// Plain-language failure ("Could not move playback...") or null.
  final String? error;
  final bool reconnecting;

  /// The Cast route (Chromecast and the like) is offered.
  final bool canCast;

  /// Multi-room / Caldera speaker sync is offered.
  final bool canSync;

  /// False when nothing is playing (a move needs a track): the list is shown, picking says so.
  final bool canPick;
}

/// The Play on data and commands over the app's device session (the companion remote and cast), as the NG
/// Speakers panel needs them. Tests pass a fake.
abstract interface class NgSpeakersSource implements Listenable {
  NgSpeakersSnapshot get snapshot;

  Future<void> reload();

  /// Moves the music to [speaker] (This TV brings it back); pairs first when the device asks for a code.
  Future<void> choose(BuildContext context, NgSpeaker speaker);

  Future<void> forget(NgSpeaker speaker);

  /// The Cast device picker.
  Future<void> cast(BuildContext context);

  /// Multi-room / Caldera speaker sync.
  Future<void> sync(BuildContext context);

  /// Keith's full picker: manual connection and the "allow playback on this device" settings.
  Future<void> advanced(BuildContext context);
}
