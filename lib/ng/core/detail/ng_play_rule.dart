import 'dart:convert';

import '../../../media/media_item.dart';
import '../../../services/base_shared_preferences_service.dart';
import '../titles/title_identity.dart';
import 'ng_versions.dart';

/// What "When I press Play" does on one title with several copies: start on the best copy ([NgPlayRule.best],
/// the default), always on a given resolution or edition ([NgPlayRule.always]), or on the copy played last
/// ([NgPlayRule.last]). The rule is kept per title (across all its copies); 3D is never chosen by any rule.
class NgPlayRule {
  const NgPlayRule._(this.kind, this.token);

  static const NgPlayRule best = NgPlayRule._(NgPlayRuleKind.best, null);
  static const NgPlayRule last = NgPlayRule._(NgPlayRuleKind.last, null);

  /// Always the copy that matches [token] (see [ngPlayRuleToken]).
  const NgPlayRule.always(String this.token) : kind = NgPlayRuleKind.always;

  final NgPlayRuleKind kind;
  final String? token;

  /// "best", "last" or "always:" plus the token, as stored.
  String get encoded => kind == NgPlayRuleKind.always ? 'always:$token' : kind.name;

  static NgPlayRule decode(String? raw) {
    if (raw == null) return best;
    if (raw == 'last') return last;
    if (raw.startsWith('always:') && raw.length > 7) return NgPlayRule.always(raw.substring(7));
    return best;
  }

  @override
  bool operator ==(Object other) => other is NgPlayRule && other.kind == kind && other.token == token;

  @override
  int get hashCode => Object.hash(kind, token);
}

enum NgPlayRuleKind { best, always, last }

/// What a copy is called in a rule: its resolution word, plus its edition when it has one ("4K", "1080p|Extended").
/// Null when the copy has neither (nothing to match on).
String? ngPlayRuleToken(NgVersionOption o) {
  final res = o.resolutionWord;
  final edition = o.edition;
  if (res == null && edition == null) return null;
  return [?res, ?edition].join('|');
}

/// The options a rule can name: one per distinct token, best first, never 3D.
List<NgVersionOption> ngPlayRuleChoices(List<NgVersionOption> options) {
  final seen = <String>{};
  final out = <NgVersionOption>[];
  for (final o in options) {
    final token = ngPlayRuleToken(o);
    if (!o.stereo3d && token != null && seen.add(token)) out.add(o);
  }
  return out;
}

/// The option [rule] points at, or null when the rule is not [NgPlayRuleKind.always] or no copy matches (the caller
/// then falls back to the best copy).
NgVersionOption? ngOptionForRule(List<NgVersionOption> options, NgPlayRule rule) {
  if (rule.kind != NgPlayRuleKind.always) return null;
  for (final o in options) {
    if (!o.stereo3d && ngPlayRuleToken(o) == rule.token) return o;
  }
  return null;
}

/// The option Play starts on: the copy in progress first (Play resumes it), then [rule] ([lastKey] is the copy the
/// viewer chose last, used by [NgPlayRuleKind.last]), then the best non-3D copy.
NgVersionOption? ngStartOptionFor(List<NgVersionOption> options, {NgPlayRule rule = NgPlayRule.best, String? lastKey}) {
  final ruled = switch (rule.kind) {
    NgPlayRuleKind.always => ngOptionForRule(options, rule)?.key,
    NgPlayRuleKind.last => lastKey,
    NgPlayRuleKind.best => null,
  };
  return ngStartOption(options, preferredKey: ruled);
}

/// The key a title's rule is stored under: its smallest identity key (stable across copies and servers), else the
/// item's own key.
String ngPlayRuleKey(MediaItem item) {
  final keys = titleIdentityKeys(item).toList()..sort();
  return keys.isEmpty ? item.globalKey : keys.first;
}

/// The stored rules, title key to [NgPlayRule.encoded].
final ngPlayRulesPref = JsonPref<Map<String, String>>(
  'ng_play_rules',
  defaultValue: const {},
  encode: json.encode,
  decode: (raw) => {for (final e in (raw as Map).entries) '${e.key}': '${e.value}'},
);

