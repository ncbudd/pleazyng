import 'package:flutter/widgets.dart';

import '../../../media/media_item.dart';
import '../kit/ng_buttons.dart';
import '../player/ng_player_osd.dart' show NgPlayerStrings;
import 'ng_detail_actions.dart';
import 'ng_detail_parts.dart';

/// The quiet info line on a detail page: what Play will do with the audio and subtitles ("Audio English · Atmos
/// 5.1 · Subtitles Off"), worked out by Keith's own track ladder (via [NgDetailActions.playbackTracksLine]).
/// Read only: changing them stays in More. Shows nothing until the server has answered, and when it has no
/// track rows.
class NgTracksLine extends StatefulWidget {
  const NgTracksLine({super.key, required this.item, required this.actions, this.mediaIndex});

  final MediaItem item;
  final NgDetailActions actions;
  final int? mediaIndex;

  @override
  State<NgTracksLine> createState() => _NgTracksLineState();
}

class _NgTracksLineState extends State<NgTracksLine> {
  String? _line;
  String? _loadedFor;

  String get _key => '${widget.item.globalKey}:${widget.mediaIndex}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(NgTracksLine old) {
    super.didUpdateWidget(old);
    if (_key != _loadedFor) _load();
  }

  void _load() {
    final key = _key;
    _loadedFor = key;
    widget.actions.playbackTracksLine(context, widget.item, mediaIndex: widget.mediaIndex).then((line) {
      if (mounted && _loadedFor == key) setState(() => _line = line);
    });
  }

  @override
  Widget build(BuildContext context) {
    final line = _line;
    if (line == null || line.isEmpty) return const SizedBox.shrink();
    return NgFactsLine(key: const ValueKey('ng-tracks-line'), [line]);
  }
}

/// The "Audio & subtitles" pill of the movie and show pages (S4): the tracks Play will use ("English · Off") sit on
/// the pill, and OK opens the real chooser (the "Choose tracks before playback" one), so a track can be changed
/// from here. The pick is kept for Play; the pill then shows it. It appears once the server has answered with track
/// rows.
class NgAudioSubsPill extends StatefulWidget {
  const NgAudioSubsPill({
    super.key,
    required this.item,
    required this.actions,
    this.mediaIndex,
    this.underlay,
    this.height,
  });

  final MediaItem item;
  final NgDetailActions actions;
  final int? mediaIndex;
  final Color? underlay;
  final double? height;

  /// A long track line ends in an ellipsis after this width, so the pill never runs into More.
  static const double detailMaxWidth = 150;

  @override
  State<NgAudioSubsPill> createState() => _NgAudioSubsPillState();
}

class _NgAudioSubsPillState extends State<NgAudioSubsPill> {
  String? _line;
  String? _loadedFor;

  String get _key => '${widget.item.globalKey}:${widget.mediaIndex}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(NgAudioSubsPill old) {
    super.didUpdateWidget(old);
    if (_key != _loadedFor) _load();
  }

  void _load() {
    final key = _key;
    _loadedFor = key;
    widget.actions.playbackTracksLine(context, widget.item, mediaIndex: widget.mediaIndex, short: true).then((line) {
      if (mounted && _loadedFor == key) setState(() => _line = line);
    });
  }

  Future<void> _choose() async {
    final chose = await widget.actions.chooseAudioAndSubtitles(context, widget.item, mediaIndex: widget.mediaIndex);
    if (chose && mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final line = _line;
    if (line == null || line.isEmpty) return const SizedBox.shrink();
    return NgPill(
      key: const ValueKey('ng-audio-subs'),
      label: NgPlayerStrings.audioAndSubtitles,
      detail: line,
      detailMaxWidth: NgAudioSubsPill.detailMaxWidth,
      icon: 'sub',
      underlay: widget.underlay,
      height: widget.height,
      onPressed: _choose,
    );
  }
}
