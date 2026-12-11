import 'package:intl/intl.dart';

import '../../../i18n/locale_preferences.dart';
import '../../../i18n/strings.g.dart';
import '../../../media/media_item.dart';
import '../../../media/media_person.dart';
import '../../../media/media_server_client.dart';
import 'ng_person_controller.dart';

/// [NgPersonSource] on one server's media client: the person's details and every title the server lists for them.
class AppPersonSource implements NgPersonSource {
  AppPersonSource({required this.client, required this.personId});

  final MediaServerClient? client;
  final String personId;

  /// The most titles one page asks for, and the most the page lists (a person with more is cut here).
  static const int pageSize = 200;
  static const int maxTitles = 1000;

  @override
  Future<NgPersonDetailsView?> details() async {
    final c = client;
    if (c == null) return null;
    final MediaPersonDetails d = await c.fetchPersonDetails(personId);
    if (d.isEmpty) return null;
    return (biography: d.biography, facts: ngPersonFacts(d, DateTime.now()));
  }

  @override
  Future<List<MediaItem>> titles() async {
    final c = client;
    if (c == null) throw StateError('no client for the person\'s server');
    final out = <MediaItem>[];
    while (out.length < maxTitles) {
      final page = await c.fetchPersonMediaPage(personId, start: out.length, size: pageSize);
      out.addAll(page.items);
      if (page.items.length < pageSize || out.length >= page.totalCount) break;
    }
    return out;
  }
}

/// "Born Nov 4, 1960 (age 66) · Sydney, Australia", with the death date for someone who has died; null without any.
String? ngPersonFacts(MediaPersonDetails d, DateTime today, {String? locale}) {
  final name = locale ?? LocalePreferences.formattingLocaleName;
  String fmt(DateTime date) => DateFormat.yMMMMd(name).format(date);
  final s = t.discover.person;
  final age = d.ageOn(today);
  final parts = <String>[
    if (d.birthDate case final born?)
      '${s.born} ${age != null && d.deathDate == null ? s.dateWithAge(date: fmt(born), age: age) : fmt(born)}',
    if (d.deathDate case final died?)
      '${s.died} ${age != null ? s.dateWithAgeAtDeath(date: fmt(died), age: age) : fmt(died)}',
    if (d.birthPlace case final place? when place.trim().isNotEmpty) place.trim(),
  ];
  return parts.isEmpty ? null : parts.join(' · ');
}
