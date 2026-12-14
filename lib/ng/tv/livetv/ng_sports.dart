import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../../i18n/locale_preferences.dart';
import '../../../i18n/strings.g.dart';
import '../../../iptv/iptv_source_repository.dart';
import '../../../iptv/iptv_sports_guide.dart';
import '../../../profiles/active_profile_provider.dart';
import '../../../profiles/profile.dart';
import '../../../services/base_shared_preferences_service.dart';
import '../../../utils/formatters.dart';
import '../../core/livetv/ng_livetv_extras_model.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_glyph.dart';
import '../kit/ng_kit_theme.dart';
import '../kit/ng_overlays.dart';
import '../kit/ng_rows.dart';
import '../kit/ng_states.dart';
import '../theme/ng_tokens.dart';
import '../../../utils/snackbar_helper.dart';

/// The Sports tab of `liv-05`: matches found in the IPTV guide for the next three days, a chip per competition,
/// grouped On now, Later today, then by day. OK watches the match on its channel (a choice when two channels carry
/// it); Hold OK follows or stops following one of its teams (Keith's per-team favourite). The source reads the
/// guide and saves followed teams the way his `IptvSportsScreen` did.
class NgSports extends StatefulWidget {
  const NgSports({super.key, required this.source, required this.onUp, required this.onWatch, this.hostNode});

  final NgSportsSource source;

  /// Up from the chips: back to the page's tabs.
  final VoidCallback onUp;

  /// OK on a match: the page jumps to this channel and programme in the guide (Keith's `IptvSportsFeed` result).
  final void Function(IptvSportsFeed feed) onWatch;
  final FocusNode? hostNode;

  @override
  State<NgSports> createState() => _NgSportsState();
}

enum _SportsFilter { all, followed }

class _NgSportsState extends State<NgSports> {
  _SportsFilter _filter = _SportsFilter.all;
  String? _competition;
  final Map<String, FocusNode> _chipNodes = {};
  final FocusNode _firstRow = FocusNode(debugLabel: 'ltv-sports-first-row');

  @override
  void initState() {
    super.initState();
    widget.source.addListener(_changed);
    unawaited(widget.source.load());
  }

  @override
  void dispose() {
    widget.source.removeListener(_changed);
    for (final n in _chipNodes.values) {
      n.dispose();
    }
    _firstRow.dispose();
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  FocusNode _node(String id) => _chipNodes.putIfAbsent(id, () => FocusNode(debugLabel: 'ltv-sports-chip-$id'));

  bool _followedFixture(IptvSportsFixture f) =>
      widget.source.isFollowed(f.firstTeam) || widget.source.isFollowed(f.secondTeam);

  List<IptvSportsFixture> get _shown => [
    for (final f in widget.source.fixtures)
      if ((_filter == _SportsFilter.all || _followedFixture(f)) &&
          (_competition == null || f.competition == _competition))
        f,
  ];

  Future<void> _watch(IptvSportsFixture f) async {
    if (f.feeds.isEmpty) return;
    if (f.feeds.length == 1) {
      widget.onWatch(f.feeds.single);
      return;
    }
    final i = await showNgChoiceDialog<int>(
      context,
      title: '${f.firstTeam} · ${f.secondTeam}',
      options: [for (var n = 0; n < f.feeds.length; n++) (n, f.feeds[n].channel.displayName)],
    );
    if (!mounted || i == null) return;
    widget.onWatch(f.feeds[i]);
  }

  Future<void> _menu(IptvSportsFixture f) async {
    final d = t.ng.s3c.sports;
    final team = await showNgChoiceDialog<String>(
      context,
      title: '${f.firstTeam} · ${f.secondTeam}',
      options: [
        for (final name in [f.firstTeam, f.secondTeam])
          (name, widget.source.isFollowed(name) ? d.unfollow(team: name) : d.follow(team: name)),
      ],
    );
    if (!mounted || team == null) return;
    await widget.source.toggleTeam(context, team);
  }

  KeyEventResult _onChipKey(FocusNode node, KeyEvent event) {
    if (event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.arrowUp) {
      widget.onUp();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  String _dayLabel(DateTime day) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(day.year, day.month, day.day);
    if (target == today) return t.ng.s3c.sports.later;
    if (target == DateTime(today.year, today.month, today.day + 1)) return t.liveTv.tomorrow;
    return DateFormat('EEEE', LocalePreferences.formattingLocaleName).format(target);
  }

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final source = widget.source;
    final d = t.ng.s3c.sports;
    Widget block(String title, {String? body}) => Align(
      alignment: Alignment.topLeft,
      child: Padding(
        padding: const EdgeInsets.only(top: 40),
        child: NgStateBlock(icon: 'live', title: title, body: body ?? ''),
      ),
    );
    if (source.loading) return const SizedBox.shrink();
    if (source.failed) return block(t.liveTv.guideReloadFailed);
    if (source.fixtures.isEmpty) return block(d.nothing);

    final competitions = <String>{
      for (final f in source.fixtures)
        if (f.competition.isNotEmpty) f.competition,
    }.toList()..sort();
    final shown = _shown;
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    final children = <Widget>[];
    String? section;
    var first = true;
    for (final f in shown) {
      final start = DateTime.fromMillisecondsSinceEpoch(f.startsAt * 1000);
      final live = f.startsAt <= now;
      final label = live ? d.onNow : _dayLabel(start);
      if (label != section) {
        section = label;
        children.add(
          Padding(
            padding: EdgeInsets.only(left: 12, top: children.isEmpty ? 0 : 14, bottom: 4),
            child: Text(label, style: NgKit.text(13, 18, tokens.textSecondary, weight: FontWeight.w600)),
          ),
        );
      }
      final time = formatClockTime(start, is24Hour: MediaQuery.alwaysUse24HourFormatOf(context));
      final caption = [if (f.competition.isNotEmpty) f.competition, if (!live) time].join(' · ');
      final feed = f.feeds.isEmpty ? null : f.feeds.first.channel;
      final followed = _followedFixture(f);
      children.add(
        NgRow(
          key: ValueKey('ng-sport-${f.startsAt}-${f.firstTeam}'),
          focusNode: first ? _firstRow : null,
          label: d.matchup(first: f.firstTeam, second: f.secondTeam),
          caption: caption.isEmpty ? null : caption,
          height: 54,
          leading: SizedBox(width: 20, child: followed ? NgGlyph('star', size: 16, color: tokens.accent) : null),
          end: feed == null
              ? NgRowEnd.value(d.noChannel, chevron: false)
              : NgRowEnd.value(d.watch(channel: feed.displayName)),
          enabled: feed != null,
          onPressed: () => unawaited(_watch(f)),
          onMenu: () => unawaited(_menu(f)),
        ),
      );
      first = false;
    }

    return Focus(
      focusNode: widget.hostNode,
      canRequestFocus: false,
      skipTraversal: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Focus(
            canRequestFocus: false,
            skipTraversal: true,
            onKeyEvent: _onChipKey,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  NgChip(
                    key: const ValueKey('ng-sport-chip-all'),
                    label: d.all,
                    chosen: _filter == _SportsFilter.all && _competition == null,
                    focusNode: _node('all'),
                    onPressed: () => setState(() {
                      _filter = _SportsFilter.all;
                      _competition = null;
                    }),
                  ),
                  const SizedBox(width: 8),
                  if (source.fixtures.any(_followedFixture)) ...[
                    NgChip(
                      key: const ValueKey('ng-sport-chip-followed'),
                      label: d.followingOnly,
                      chosen: _filter == _SportsFilter.followed,
                      focusNode: _node('followed'),
                      onPressed: () => setState(() {
                        _filter = _SportsFilter.followed;
                        _competition = null;
                      }),
                    ),
                    const SizedBox(width: 8),
                  ],
                  for (final c in competitions) ...[
                    NgChip(
                      key: ValueKey('ng-sport-chip-$c'),
                      label: c,
                      chosen: _competition == c,
                      focusNode: _node(c),
                      onPressed: () => setState(() {
                        _competition = c;
                        _filter = _SportsFilter.all;
                      }),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: shown.isEmpty
                ? Padding(
                    padding: const EdgeInsets.only(top: 24),
                    child: Text(d.nothing, style: NgKit.text(14, 20, tokens.textSecondary, weight: FontWeight.w500)),
                  )
                : NgSheetList(
                    key: ValueKey('ng-sports-list-${_filter.name}-$_competition'),
                    fadeColor: tokens.base,
                    gap: 6,
                    children: children,
                  ),
          ),
        ],
      ),
    );
  }
}

/// Keith's sports data: the IPTV channels and the next three days of matchup programmes, and the followed teams
/// kept per profile in shared preferences. Both are dropped if the active profile changes while they load.
class AppNgSportsSource extends NgSportsSource {
  AppNgSportsSource({required this.repository, required this.profiles, required this.profileId});

  final IptvSourceRepository repository;
  final ActiveProfileProvider profiles;
  final String profileId;

  List<IptvSportsFixture> _fixtures = const [];
  Set<String> _followed = {};
  bool _loading = true;
  bool _failed = false;
  bool _busy = false;
  bool _disposed = false;

  String get _key => profileScopedPrefsKey(profileId, 'iptv_sports_teams');
  bool get _owned => !_disposed && profiles.activeId == profileId;

  @override
  bool get loading => _loading;
  @override
  bool get failed => _failed;
  @override
  bool get busy => _busy;
  @override
  List<IptvSportsFixture> get fixtures => _fixtures;
  @override
  bool isFollowed(String team) => _followed.contains(IptvSportsFixture.teamKey(team));

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  @override
  Future<void> load() async {
    _loading = true;
    _failed = false;
    notifyListeners();
    try {
      final now = DateTime.now();
      final prefs = await BaseSharedPreferencesService.sharedCache();
      if (!_owned) return;
      final followed = (prefs.getStringList(_key) ?? []).toSet();
      final channels = await repository.channels(profileId);
      final programmes = await repository.schedule(
        profileId,
        now,
        now.add(const Duration(days: 3)),
        matchupsOnly: true,
      );
      if (!_owned) return;
      _followed = followed;
      _fixtures = IptvSportsFixture.fromGuide(channels, programmes);
    } on Object {
      if (!_owned) return;
      _failed = true;
    }
    _loading = false;
    notifyListeners();
  }

  @override
  Future<void> toggleTeam(BuildContext context, String team) async {
    if (_busy || !_owned) return;
    _busy = true;
    notifyListeners();
    try {
      final prefs = await BaseSharedPreferencesService.sharedCache();
      if (!_owned) return;
      final next = (prefs.getStringList(_key) ?? []).toSet();
      final key = IptvSportsFixture.teamKey(team);
      if (!next.remove(key)) next.add(key);
      await prefs.setStringList(_key, next.toList()..sort());
      if (_owned) _followed = next;
    } on Object {
      // Keep the previous followed teams when saving fails.
      if (context.mounted && _owned) {
        showSnackBar(context, t.iptv.genericError);
      }
    } finally {
      _busy = false;
      if (!_disposed) notifyListeners();
    }
  }
}
