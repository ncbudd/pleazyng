import '../../../i18n/strings.g.dart';

/// Words that keep their capital in an English sentence-case label (brands and product names).
const _kept = {
  'Hz',
  'kHz',
  'dB',
  'ms',
  'Dolby',
  'Plex',
  'Jellyfin',
  'Emby',
  'Atmos',
  'Bluetooth',
  'Android',
  'Seerr',
  'Trakt',
  'Apple',
  'Google',
};

/// Labels written as exact phrases that sentence case would get wrong.
const _exact = {'Dolby Audio': 'Dolby Audio', 'Dolby Vision': 'Dolby Vision'};

/// His "sync" rows carry the names the More sheet and the timing panel use in NG.
String? _timingName(String text) {
  if (text == t.videoSettings.audioSync) return t.ng.s3c.player.panels.audioTiming;
  if (text == '${t.videoSettings.subtitleSync} (${t.videoControls.secondarySubtitle})') {
    return t.ng.s3c.timing.secondSubtitleTiming;
  }
  if (text == t.videoSettings.subtitleSync) return t.ng.s3c.player.panels.subtitleTiming;
  return null;
}

bool _keep(String w) => (w.length >= 2 && w == w.toUpperCase()) || w.contains(RegExp(r'[0-9]')) || _kept.contains(w);

String _lowerFirst(String w) => w.isEmpty ? w : w[0].toLowerCase() + w.substring(1);

/// "Playback Settings" as "Playback settings": the TV front end writes labels in sentence case while his strings
/// are in Title Case. Only English is touched (other languages have their own capital rules); acronyms (HDR), words
/// with digits and brand names keep their capitals; a label that is already sentence case is left alone.
String ngSentenceCase(String text) {
  if (LocaleSettings.currentLocale.languageCode != 'en') return text;
  final timing = _timingName(text);
  if (timing != null) return timing;
  final exact = _exact[text];
  if (exact != null) return exact;
  final words = text.split(' ');
  if (words.length < 2) return text;
  String tail(String w) => w.contains('-')
      ? w.split('-').map((p) => _keep(p) ? p : _lowerFirst(p)).join('-')
      : (_keep(w) ? w : _lowerFirst(w));
  final first = words.first.contains('-')
      ? [for (final (i, p) in words.first.split('-').indexed) i == 0 || _keep(p) ? p : _lowerFirst(p)].join('-')
      : words.first;
  return [first, for (final w in words.skip(1)) tail(w)].join(' ');
}
