import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/i18n/strings.g.dart';
import 'package:plezy/ng/tv/kit/ng_sentence_case.dart';

void main() {
  test('Title Case labels become sentence case; acronyms, digits and brands keep their capitals', () {
    LocaleSettings.setLocaleSync(AppLocale.en);
    expect(ngSentenceCase('Playback Settings'), 'Playback settings');
    expect(ngSentenceCase('Playback Speed'), 'Playback speed');
    expect(ngSentenceCase('Auto-Play Next'), 'Auto-play next');
    expect(ngSentenceCase('HDR Tone Mapping'), 'HDR tone mapping');
    expect(ngSentenceCase('Normalize Loudness'), 'Normalize loudness');
    expect(ngSentenceCase('Dolby Audio'), 'Dolby Audio');
    expect(ngSentenceCase('Plex Server Quality'), 'Plex server quality');
    expect(ngSentenceCase('Subtitles'), 'Subtitles');
    expect(ngSentenceCase('Audio sync'), 'Audio sync');
    expect(ngSentenceCase(t.videoSettings.audioSync), 'Audio timing');
    expect(ngSentenceCase(t.videoSettings.subtitleSync), 'Subtitle timing');
    expect(
      ngSentenceCase('${t.videoSettings.subtitleSync} (${t.videoControls.secondarySubtitle})'),
      'Second subtitle timing',
    );
  });

  test('other languages are left alone', () async {
    await LocaleSettings.setLocale(AppLocale.de);
    expect(ngSentenceCase('Playback Settings'), 'Playback Settings');
    LocaleSettings.setLocaleSync(AppLocale.en);
  });
}
