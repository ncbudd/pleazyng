import 'package:flutter/widgets.dart';

import '../../../media/media_item.dart';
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
