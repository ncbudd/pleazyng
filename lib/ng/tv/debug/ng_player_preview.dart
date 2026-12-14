import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/player/ng_player_model.dart';
import '../../../services/sleep_timer_service.dart';
import '../player/ng_player_more.dart';
import '../player/ng_player_osd.dart';
import '../../../navigation/tv_screen_hooks.dart';
import '../player/ng_player_panels.dart';
import '../player/ng_stream_page.dart';
import '../player/ng_subtitle_search.dart';
import '../player/ng_track_dialogs.dart';
import '../requests/ng_requests.dart' show ngChoice;
import '../settings/pages/ng_set_subtitle_style.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../player/ng_version_quality.dart';

/// Debug-only (`--dart-define=NG_PREVIEW=player`): the TV player controls over a dark frame with a made-up
/// episode, for emulator checks that must not press Play on a real library item. Nothing is played or sent:
/// position runs on a timer, and every command only shows what it would do in the notice at the top right.
class NgPlayerPreview extends StatefulWidget {
  const NgPlayerPreview({super.key});

  @override
  State<NgPlayerPreview> createState() => _NgPlayerPreviewState();
}

class _NgPlayerPreviewState extends State<NgPlayerPreview> implements NgPlayerCommands {
  late final ValueNotifier<NgPlayerState> _state = ValueNotifier(_make());
  Timer? _tick;
  String? _notice;
  Duration _position = const Duration(minutes: 12, seconds: 5);
  bool _playing = true;
  double _speed = 1.0;
  double _zoom = 1.0;
  final _autoPlayNext = ValueNotifier<bool>(true);

  static const _chapters = [
    NgPlayerChapter(start: Duration.zero, title: 'Cold open'),
    NgPlayerChapter(start: Duration(minutes: 6), title: 'Opening titles'),
    NgPlayerChapter(start: Duration(minutes: 13), title: 'The meeting'),
    NgPlayerChapter(start: Duration(minutes: 27), title: 'The long way home'),
    NgPlayerChapter(start: Duration(minutes: 41), title: 'Credits'),
  ];

  NgPlayerState _make() => NgPlayerState(
    title: 'Preview show',
    facts: 'S1 E4 · A made-up episode · 4K · English DD+ 5.1',
    position: _position,
    duration: const Duration(minutes: 47),
    playing: _playing,
    chapters: _chapters,
    versionLabel: '4K',
    isEpisode: true,
    canPrevious: true,
    canNext: true,
    canStop: true,
    notice: _notice,
    summary:
        'A made-up synopsis for the pause panel: two lines at most, so a long description is cut with an ellipsis '
        'and never pushes the controls around. Nothing here comes from a server.',
    skip: const NgSkipOffer(
      kind: NgSkipKind.intro,
      end: Duration(minutes: 13),
      shownFrom: Duration(minutes: 11, seconds: 50),
      shownUntil: Duration(minutes: 13),
    ),
    audio: const [
      NgPlayerTrack(id: 'a1', label: 'English', detail: 'DD+ 5.1', selected: true),
      NgPlayerTrack(id: 'a2', label: 'Español', detail: 'DD 5.1'),
    ],
    subtitles: const [
      NgPlayerTrack(id: 's1', label: 'English', selected: true),
      NgPlayerTrack(id: 's2', label: 'Español'),
    ],
    fineTune: const NgFineTune(subtitleTiming: '0.0 s', subtitleStyle: 'Medium', audioTiming: '0 ms'),
  );

  void _publish([String? notice]) {
    _notice = notice ?? _notice;
    _state.value = _make();
  }

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!_playing) return;
      _position += const Duration(seconds: 1);
      _publish();
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _autoPlayNext.dispose();
    _state.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: const Color(0xFF14110F),
    body: NgPlayerOsd(
      state: _state,
      commands: this,
      onOpenTracks: () => unawaited(showNgTracksSheet(context, state: _state, commands: this)),
      onOpenChapters: () => _publish('Chapters (preview)'),
    ),
  );

  @override
  void playPause() {
    _playing = !_playing;
    _publish();
  }

  @override
  void seekTo(Duration position) {
    _position = position;
    _publish();
  }

  @override
  void skip() {
    _position = const Duration(minutes: 13);
    _publish('Skipped the intro');
  }

  @override
  void playNext() => _publish('Would play the next episode');

  @override
  void playPrevious() => _publish('Would play the previous episode');

  @override
  void stop() => _publish('Would stop and leave');

  @override
  void dismissUpNext() {}

  @override
  void playQueueEntry(String id) => _publish('Would play $id');

  @override
  void selectAudio(String id) => _publish('Would pick audio $id');

  @override
  void selectSubtitle(String? id) => _publish('Would pick subtitles $id');

  @override
  void openVersions(BuildContext context) => unawaited(
    showNgVersionQualitySheet(
      context,
      config: NgVersionQualityConfig(
        title: 'Version and quality',
        versions: const [
          NgVersionQualityOption(label: '4K HDR · Remux', selected: true),
          NgVersionQualityOption(label: '1080p · x265'),
          NgVersionQualityOption(label: '720p · x264'),
        ],
        qualities: const [
          NgVersionQualityOption(label: 'Original', detail: '38.2 GB', selected: true),
          NgVersionQualityOption(label: '1080p 8 Mbps', detail: '2.7 GB'),
          NgVersionQualityOption(label: '720p 4 Mbps', detail: '1.4 GB'),
          NgVersionQualityOption(label: '480p 1.5 Mbps', detail: '0.5 GB', enabled: false),
        ],
        onVersion: (i) => _publish('Would switch to version ${i + 1}'),
        onQuality: (i) => _publish('Would switch to quality ${i + 1}'),
      ),
    ),
  );

  @override
  void openMore(BuildContext context) => unawaited(
    showNgMoreSheet(
      context,
      config: NgMoreConfig(
        title: 'Preview show',
        speed: _speed,
        onSpeed: (rate) async {
          _speed = rate;
          _publish('Would set speed $rate');
        },
        zoom: _zoom,
        onZoom: (zoom) {
          _zoom = zoom;
          _publish('Would set zoom $zoom');
        },
        autoPlayNext: _autoPlayNext,
        onAutoPlayNext: (on) {
          _autoPlayNext.value = on;
          _publish('Would set auto-play next $on');
        },
        sleepTimer: SleepTimerService(),
        subtitleTiming: '0.0 s',
        openSubtitleTiming: (_) => _publish('Subtitle timing (preview)'),
        audioTiming: '0 ms',
        openAudioTiming: (_) => _publish('Audio timing (preview)'),
        // The preview has no advanced sheet; Advanced opens the stream picker with made-up streams instead.
        openAdvanced: (sheet) {
          Navigator.of(sheet).pop();
          unawaited(
            Navigator.of(
              context,
            ).push<void>(MaterialPageRoute<void>(builder: (_) => NgStreamPage(request: _fakeStreams()))),
          );
        },
      ),
    ),
  );

  TvStreamPickerRequest _fakeStreams() => TvStreamPickerRequest(
    title: 'Choose a stream',
    heading: 'Preview show',
    loading: false,
    failed: false,
    partial: true,
    stateActions: const [],
    rows: [
      TvStreamRow(
        id: 'p1',
        label: '4K · Dolby Vision',
        addonName: 'Example debrid',
        description: 'Dolby Atmos 7.1\n48 GB',
        notes: const ['3 subtitle tracks'],
        activate: () => _publish('Would play stream 1'),
        actions: [
          TvStreamAction(label: 'Play on this device', onPressed: () => _publish('Would play on this device')),
          TvStreamAction(label: 'Choose a subtitle', onPressed: () => _publish('Would choose a subtitle')),
        ],
      ),
      TvStreamRow(
        id: 'p2',
        label: 'Preview show S1E4 1080p WEB-DL DDP5.1',
        addonName: 'Example debrid',
        description: '9.8 GB',
        ready: false,
        notes: const ['Preparing through your debrid service…'],
        activate: () => _publish('Would wait for stream 2'),
      ),
      TvStreamRow(
        id: 'p3',
        label: 'preview-show-s01e04.mkv',
        addonName: 'Cloud files',
        cloud: true,
        activate: () => _publish('Would play the cloud file'),
      ),
    ],
  );

  @override
  void openSubtitleTiming(BuildContext context) => _publish('Subtitle timing (preview)');

  @override
  void openSubtitleStyle(BuildContext context) => unawaited(
    showNgOverlay<void>(
      context,
      name: 'ng-preview-subtitle-style',
      dim: NgKit.sheetDim,
      motion: NgOverlayMotion.fromRight,
      builder: (_) => NgSurfaceBox(
        width: 700,
        child: SizedBox(
          height: 640,
          child: NgSubtitleStyleBody(
            request: TvSubtitleStyleRequest(
              title: 'Subtitle style',
              onChanged: () async => _publish('Subtitle style changed (preview, not applied)'),
              onReset: () async => _publish('Subtitle style reset (preview)'),
            ),
          ),
        ),
      ),
    ),
  );

  @override
  void openAudioTiming(BuildContext context) => _publish('Audio timing (preview)');

  @override
  void findSubtitles(BuildContext context) => unawaited(
    showNgOverlay<void>(
      context,
      name: 'ng-preview-subtitle-search',
      dim: NgKit.sheetDim,
      motion: NgOverlayMotion.fromRight,
      builder: (_) => NgSurfaceBox(width: 700, child: _PreviewSubtitleSearch(onNotice: _publish)),
    ),
  );

  @override
  void openSubtitleOptions(BuildContext context) => unawaited(_trackTools(context));

  /// The preview has no track sheet footer: this picks which of its dialogs to walk, each with made-up data.
  Future<void> _trackTools(BuildContext context) async {
    const names = ['Replay lead-in', 'Attach a subtitle file', 'Choose a shared subtitle', 'Movie audio tools'];
    final pick = await ngChoice(context, const TvChoiceRequest(title: 'Track tools (preview)', labels: names));
    if (pick == null || !context.mounted) return;
    switch (pick) {
      case 0:
        final ms = await ngValueStep(
          context,
          const TvValueStepRequest(
            title: 'Subtitle replay lead-in',
            initial: 500,
            min: 0,
            max: 2500,
            step: 50,
            unit: 'ms',
          ),
        );
        _publish(ms == null ? 'Lead-in unchanged' : 'Lead-in saved: $ms ms');
      case 1:
        final r = await ngSubtitleAttach(
          context,
          TvSubtitleAttachRequest(
            title: 'Attach subtitle to server library',
            fileName: 'Preview.Show.S01E04.en.forced.srt',
            language: 'en',
            forced: true,
            hearingImpaired: false,
            languageLabel: 'Language code',
            languageHint: 'ISO 639-1, for example en or ja',
            forcedLabel: 'Forced subtitles',
            hearingImpairedLabel: 'SDH / closed captions',
            uploadLabel: 'Upload',
            invalidLanguage: 'Enter a valid ISO 639-1 language code.',
            normalizeLanguage: (text) => text.trim().length == 2 ? text.trim().toLowerCase() : null,
          ),
        );
        _publish(
          r == null ? 'Upload cancelled' : 'Would upload ${r.language} forced=${r.forced} sdh=${r.hearingImpaired}',
        );
      case 2:
        final i = await ngChoice(
          context,
          const TvChoiceRequest(
            title: 'Choose a subtitle',
            labels: ['Preview.en.srt', 'Preview.es.srt', 'Preview.fr.srt'],
          ),
        );
        _publish(i == null ? 'Nothing chosen' : 'Would add subtitle ${i + 1}');
      default:
        await ngAudioAttach(context, _PreviewAudioModel(_publish));
    }
  }

  @override
  void openSecondSubtitle(BuildContext context) => _publish('Second subtitle (preview)');

  @override
  ImageProvider? thumbnailAt(Duration at) => null;

  @override
  void exit() => Navigator.of(context).pop();
}

/// A made-up subtitle search: three matches, a language list, a hidden revision; downloads only publish a notice.
class _PreviewSubtitleSearch extends StatefulWidget {
  const _PreviewSubtitleSearch({required this.onNotice});

  final void Function(String notice) onNotice;

  @override
  State<_PreviewSubtitleSearch> createState() => _PreviewSubtitleSearchState();
}

class _PreviewSubtitleSearchState extends State<_PreviewSubtitleSearch> {
  String _language = 'English';
  String _query = '';
  bool _pickingLanguage = false;
  bool _showHidden = false;
  final Set<String> _rejected = {'r3'};

  @override
  Widget build(BuildContext context) {
    TvSubtitleResult row(String id, String title, String detail, {bool perfect = false, int? score}) {
      final rejected = _rejected.contains(id);
      return TvSubtitleResult(
        id: id,
        title: title,
        detail: rejected ? '$detail · Ignored revision' : detail,
        perfect: perfect,
        score: score,
        rejected: rejected,
        onDownload: () {
          widget.onNotice('Would download $title');
          Navigator.of(context).pop();
        },
        onToggleRejected: () => setState(() => rejected ? _rejected.remove(id) : _rejected.add(id)),
      );
    }

    final all = [
      row(
        'r1',
        'Preview.Show.S01E04.1080p.WEB-DL',
        'English · Format SRT · Provider Example',
        perfect: true,
        score: 98,
      ),
      row('r2', 'Preview Show 1x04', 'English · Hearing impaired · Format SRT · Provider Example', score: 81),
      row('r3', 'Preview.Show.S01E04.720p', 'English · Format ASS · Provider Example', score: 64),
    ];
    final shown = [
      for (final r in all)
        if (_showHidden || !r.rejected) r,
    ];
    final hidden = all.where((r) => r.rejected).length;
    return SizedBox(
      height: 560,
      child: NgSubtitleSearchBody(
        request: TvSubtitleSearchRequest(
          title: 'Search subtitles',
          languageName: _language,
          query: _query,
          queryHint: 'Preview Show',
          searching: false,
          results: shown,
          hiddenCount: hidden,
          showingHidden: _showHidden,
          onToggleHidden: hidden == 0 ? null : () => setState(() => _showHidden = !_showHidden),
          onLanguage: () => setState(() => _pickingLanguage = true),
          onQuery: (value) => setState(() => _query = value),
          onBack: () => setState(() => _pickingLanguage = false),
          languages: _pickingLanguage
              ? TvLanguageList(
                  all: const [
                    (code: 'en', name: 'English'),
                    (code: 'es', name: 'Spanish'),
                    (code: 'fr', name: 'French'),
                  ],
                  currentCode: 'en',
                  onSelected: (code, name) => setState(() {
                    _language = name;
                    _pickingLanguage = false;
                  }),
                )
              : null,
        ),
      ),
    );
  }
}

/// Made-up movie audio state; every button only changes these fields.
class _PreviewAudioModel extends ChangeNotifier implements TvAudioAttachModel {
  _PreviewAudioModel(this._notice);

  final void Function(String) _notice;
  @override
  String get title => 'Add audio file';
  @override
  String? label = 'Director commentary.mka';
  @override
  bool hasAudio = true;
  @override
  bool mix = true;
  @override
  double movieGain = 0.8;
  @override
  double voiceGain = 1;
  @override
  int delayMs = 0;
  @override
  bool get busy => false;
  @override
  String? get error => null;

  @override
  void pick({required bool mix}) {
    this.mix = mix;
    hasAudio = true;
    _notice('Would pick an audio file (mix: $mix)');
    notifyListeners();
  }

  @override
  void setMovieGain(double value) {
    movieGain = value;
    notifyListeners();
  }

  @override
  void setVoiceGain(double value) {
    voiceGain = value;
    notifyListeners();
  }

  @override
  void commitGain() => _notice('Volumes saved (preview)');

  @override
  void nudgeDelay(int deltaMs) {
    delayMs += deltaMs;
    notifyListeners();
  }

  @override
  void clear() {
    hasAudio = false;
    notifyListeners();
  }
}
