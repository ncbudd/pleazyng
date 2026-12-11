import 'package:flutter/widgets.dart';

/// The four filters of the Recordings page (liv-03).
enum NgRecChip { recorded, comingUp, series, problems }

/// What a row is. The kind decides which Keith action OK runs and which ones Hold OK offers.
enum NgRecKind {
  /// A recording made on this device (IPTV capture).
  localRecording,

  /// A recording on a Dispatcharr DVR.
  dispatcharrRecording,

  /// A recording the device has scheduled (IPTV capture).
  localSchedule,

  /// A recording a Plex or Jellyfin DVR has scheduled or is making.
  serverGrab,

  /// "Record every new episode" saved on this device.
  localSeries,

  /// A recording rule on a Plex or Jellyfin DVR.
  serverRule,

  /// A recording rule on a Dispatcharr DVR.
  dispatcharrRule,

  /// Two or more recordings of one show; OK opens them.
  group,
}

/// Everything a row can do. Each one is a call Keith's Recordings tab already made.
enum NgRecAction { play, extend, stop, delete, cancel, transfer, editRule, deleteRule, removeSeries }

/// One row of the Recordings page. [ref] is Keith's own object (the recording, schedule, grab or rule) and is
/// only ever handed back to the source that made the row.
@immutable
class NgRecItem {
  const NgRecItem({
    required this.id,
    required this.kind,
    required this.chip,
    required this.title,
    required this.meta,
    required this.ref,
    this.size,
    this.recordingNow = false,
    this.problem = false,
    this.artPath,
    this.artServerId,
    this.actions = const [],
    this.primary,
    this.children = const [],
    this.glyph = 'live',
  });

  final String id;
  final NgRecKind kind;
  final NgRecChip chip;
  final String title;

  /// The second line: "Yesterday · 30 min · 5 KPIX".
  final String meta;
  final Object? ref;

  /// The right-hand text: "1.1 GB".
  final String? size;

  /// Shows the red "Recording" badge at the right.
  final bool recordingNow;

  /// Drawn in the error colour (a failed or missed recording).
  final bool problem;
  final String? artPath;
  final String? artServerId;

  /// The Hold OK menu, in order.
  final List<NgRecAction> actions;

  /// What OK does; null means OK opens the menu (or the group).
  final NgRecAction? primary;

  /// For [NgRecKind.group], the recordings inside.
  final List<NgRecItem> children;

  /// The thumb glyph when there is no art.
  final String glyph;
}

/// What the Recordings page reads and asks for. The app version wraps Keith's DVR clients, IPTV repository and
/// Dispatcharr calls (every action, dialog and confirm he had); tests use a fake.
abstract class NgRecordingsSource extends ChangeNotifier {
  bool get loading;

  /// A plain message when nothing could load (or the account is not an admin), else null.
  String? get message;

  /// A softer notice over the list (IPTV recordings failed to load) while the rest is shown.
  String? get notice;

  List<NgRecItem> items(NgRecChip chip);

  /// The chip's count, as shown after its label.
  int count(NgRecChip chip) => items(chip).length;

  Future<void> reload();

  /// Runs [action] on [item]: confirm dialogs, snackbars and the follow-up reload are the source's.
  Future<void> run(BuildContext context, NgRecItem item, NgRecAction action);

  /// The row's own name for [action] ("Delete", "Cancel recording", "Extend").
  String label(NgRecItem item, NgRecAction action);
}
