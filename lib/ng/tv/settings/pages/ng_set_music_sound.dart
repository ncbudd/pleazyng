import 'package:flutter/material.dart';

import '../../../../i18n/strings.g.dart';
import '../../music/ng_sound_page.dart';
import '../../music/ng_sound_source.dart';
import '../ng_settings.dart';
import '../ng_settings_rows.dart';
import '../../../core/music/ng_sound_model.dart';

/// Music sound as a Settings detail (Audio and subtitles > Music sound): the equaliser and the output and cache
/// rows drawn in the pane, over the same source and rows as the full page the Music player opens.
class NgSetMusicSound extends StatelessWidget {
  const NgSetMusicSound({super.key, this.sourceBuilder});

  /// Tests pass a fake source; the app reads Keith's audio policy.
  final NgSoundSource Function(BuildContext context)? sourceBuilder;

  /// A fake source for pages opened from the Audio and subtitles row (tests only).
  @visibleForTesting
  static NgSoundSource Function(BuildContext context)? debugSource;

  @override
  Widget build(BuildContext context) {
    final m = t.ng.b11.music;
    return NgSettingsPage(
      title: m.soundTitle,
      children: [
        NgPageRow(
          label: m.soundTabEq,
          page: (_) => _SoundPane(tab: NgSoundTab.equaliser, title: m.soundTabEq, sourceBuilder: sourceBuilder),
        ),
        NgPageRow(
          label: m.soundTabOutput,
          page: (_) => _SoundPane(tab: NgSoundTab.output, title: m.soundTabOutput, sourceBuilder: sourceBuilder),
        ),
      ],
    );
  }
}

class _SoundPane extends StatefulWidget {
  const _SoundPane({required this.tab, required this.title, this.sourceBuilder});

  final NgSoundTab tab;
  final String title;
  final NgSoundSource Function(BuildContext context)? sourceBuilder;

  @override
  State<_SoundPane> createState() => _SoundPaneState();
}

class _SoundPaneState extends State<_SoundPane> {
  NgSoundSource? _source;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_source == null) {
      final s =
          widget.sourceBuilder?.call(context) ??
          NgSetMusicSound.debugSource?.call(context) ??
          AppNgSoundSource(context);
      _source = s;
      s.load();
    }
  }

  @override
  void dispose() {
    final s = _source;
    if (s is ChangeNotifier) (s as ChangeNotifier).dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NgSettingsPage(
    title: widget.title,
    footer: widget.tab == NgSoundTab.equaliser ? const NgSoundHints() : null,
    children: [NgSoundBody(source: _source!, tab: widget.tab, settings: true)],
  );
}
