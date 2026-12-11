import 'package:flutter/material.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../core/titles/title_group.dart';
import '../../core/home/home_row.dart' show HomeCardShape;
import '../focus/ng_focus_key.dart';
import '../focus/ng_focus_target.dart';
import '../home/ng_captions.dart';
import '../home/ng_home_cards.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_rows.dart';

/// One title of the library's list view: the NG row with a small poster, the title with its year, and a caption of
/// the quality and the watched state. Same keys and focus contract as a grid card ([NgHomeCard]).
class NgTitleRow extends StatefulWidget {
  const NgTitleRow({
    super.key,
    required this.title,
    required this.focusKey,
    required this.onKey,
    this.onFocused,
    this.artwork,
    this.shareWatched = true,
    this.selected,
  });

  final TitleGroup title;
  final NgFocusKey focusKey;
  final bool Function(NgCardKey key) onKey;
  final VoidCallback? onFocused;
  final Widget? artwork;
  final bool shareWatched;

  /// Selection mode: whether this row is picked (null = not selecting).
  final bool? selected;

  /// Poster thumb of a row.
  static const Size thumb = Size(32, 48);

  /// Row pitch of the list.
  static const double pitch = 56;

  @override
  State<NgTitleRow> createState() => _NgTitleRowState();
}

class _NgTitleRowState extends State<NgTitleRow> {
  bool _focused = false;

  String _caption(MediaItem item) {
    final quality = NgCaptions.quality(widget.title.format);
    final parts = <String>[if (quality.isNotEmpty) quality, if (item.isWatched) t.ng.b11.library.watched];
    return parts.join(NgCaptions.separator);
  }

  @override
  Widget build(BuildContext context) {
    final item = widget.title.watchItem(shared: widget.shareWatched);
    final year = NgCaptions.year(item);
    final label = year == null ? item.displayTitle : '${item.displayTitle} ($year)';
    final caption = _caption(item);
    return NgFocusTarget(
      focusKey: widget.focusKey,
      onKeyEvent: (node, event) => ngHandleCardKey(event, widget.onKey),
      onFocusChange: (focused) {
        setState(() => _focused = focused);
        if (focused) widget.onFocused?.call();
      },
      child: GestureDetector(
        onTap: () => widget.onKey(NgCardKey.select),
        onLongPress: () => widget.onKey(NgCardKey.menu),
        child: SizedBox(
          height: NgTitleRow.pitch,
          child: NgRowView(
            label: label,
            caption: caption.isEmpty ? null : caption,
            state: _focused ? NgPartState.focus : NgPartState.rest,
            leading: ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: SizedBox.fromSize(
                size: NgTitleRow.thumb,
                child: widget.artwork ?? NgCardArt(item: item, shape: HomeCardShape.poster, size: NgTitleRow.thumb),
              ),
            ),
            end: widget.selected == null ? null : NgRowEnd.checkbox(widget.selected!),
            width: double.infinity,
            height: NgTitleRow.pitch - 4,
          ),
        ),
      ),
    );
  }
}
