import 'package:flutter/widgets.dart';

/// One song the helper proposed and the library copies that match it.
@immutable
class NgPromptMatch {
  const NgPromptMatch({
    required this.title,
    required this.artist,
    this.candidates = const [],
    this.selected,
    this.artPath,
    this.serverId,
  });

  final String title;
  final String artist;

  /// The library copies ("Album · Server"), by key.
  final List<({String key, String label})> candidates;

  /// The key of the chosen copy, null when removed or none matched.
  final String? selected;
  final String? artPath;
  final String? serverId;

  bool get missing => candidates.isEmpty;
  bool get ambiguous => candidates.length > 1;
}

@immutable
class NgPromptSnapshot {
  const NgPromptSnapshot({
    this.consent = false,
    this.busy = false,
    this.error,
    this.matches = const [],
    this.saved = false,
    this.selectedCount = 0,
    this.duration,
  });

  /// "Send my prompt to this provider" is on: nothing is sent without it.
  final bool consent;
  final bool busy;
  final String? error;
  final List<NgPromptMatch> matches;
  final bool saved;
  final int selectedCount;

  /// Total length of the chosen songs when the server told it.
  final Duration? duration;
}

/// The prompt playlist over Keith's provider, matching and playlist saving. Tests pass a fake.
abstract interface class NgPromptSource implements Listenable {
  NgPromptSnapshot get snapshot;

  /// The texts live here so the provider settings survive a rebuild.
  TextEditingController get endpoint;
  TextEditingController get model;
  TextEditingController get apiKey;
  TextEditingController get prompt;
  TextEditingController get title;

  Future<void> load();
  void setConsent(bool on);
  Future<void> generate();
  void cancel();
  void choose(int index, String? key);
  void move(int from, int to);
  Future<void> play();

  /// Saves the chosen songs as a playlist named [title].
  Future<void> save(String name);
}
