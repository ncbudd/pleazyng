import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../../../i18n/locale_preferences.dart';
import '../../../i18n/strings.g.dart';
import '../../../iptv/iptv_sports_guide.dart';
import '../../../mixins/refreshable.dart';
import '../../../media/ids.dart';
import '../../../media/media_item_types.dart';
import '../../../models/livetv_channel.dart';
import '../../../models/livetv_hub_result.dart';
import '../../../models/livetv_program.dart';
import '../../../navigation/main_screen_scope.dart';
import '../../../profiles/active_profile_provider.dart';
import '../../../iptv/iptv_source_repository.dart';
import '../../../providers/multi_server_provider.dart';
import '../../../screens/iptv/iptv_sources_settings_screen.dart';
import '../../../screens/iptv/iptv_sports_screen.dart';
import '../../../screens/iptv/iptv_vod_screen.dart';
import '../../../screens/livetv/live_tv_actions_mixin.dart';
import '../../../screens/livetv/live_tv_screen.dart';
import 'ng_show_schedule.dart';
import '../../../services/settings_service.dart';
import '../../../utils/snackbar_helper.dart';
import '../../../widgets/settings_builder.dart';
import '../../../widgets/system_clock.dart';
import '../../core/livetv/ng_livetv_model.dart';
import '../focus/ng_back_ladder.dart';
import '../kit/ng_buttons.dart';
import '../kit/ng_dialogs.dart';
import '../kit/ng_headers.dart';
import '../kit/ng_states.dart';
import '../theme/ng_tokens.dart';
import 'ng_livetv_guide.dart';
import 'ng_livetv_source.dart';
import 'ng_onnow.dart';
import 'ng_onnow_source.dart';
import 'ng_recordings.dart';
import 'ng_recordings_source.dart';
import 'ng_guide_search.dart';
import 'ng_reorder_favorites.dart';
import 'ng_sports.dart';
import 'ng_vod.dart';

/// What the Live TV page does besides drawing: tune, open the programme sheet, search, and hand over to Keith's
/// screens (the live player, his tabs, IPTV, the classic Live TV). The app version calls Keith's code; tests
/// record the calls.
abstract class NgLiveTvActions {
  const NgLiveTvActions();

  Future<void> tune(BuildContext context, LiveTvChannel channel, List<LiveTvChannel> channels);

  /// Keith's programme sheet (Watch, Record, all air times, show schedule): the stopgap for the NG sheet.
  void showProgram(BuildContext context, LiveTvChannel channel, LiveTvProgram program, ValueChanged<bool> onRecording);

  void search(
    BuildContext context,
    List<LiveTvChannel> channels,
    void Function(LiveTvChannel) onChannel,
    void Function(LiveTvChannel, LiveTvProgram) onProgram,
  );

  void reorderFavorites(BuildContext context, NgLiveTvSource source);

  /// Keith's whole Live TV screen: every tab, bar action and sheet he has.
  void openClassic(BuildContext context);

  void openIptvSources(BuildContext context);
  void openVod(BuildContext context);
  Future<IptvSportsFeed?> openSports(BuildContext context);

  /// On now: OK on a card (watch it, the show's schedule, or the programme sheet) and Hold OK (the sheet).
  void openOnNow(BuildContext context, LiveTvHubEntry entry, List<LiveTvChannel> channels);
  void sheetOnNow(BuildContext context, LiveTvHubEntry entry, List<LiveTvChannel> channels);

  /// The Recordings tab (liv-03); null in tests that do not draw it. [hostNode] holds focus while the tab does.
  Widget? recordings(BuildContext context, VoidCallback focusTabs, FocusNode hostNode);
  Future<void> reloadRecordings();

  /// The Sports tab (liv-05): matches in the IPTV guide; OK on one calls [onWatch]. Null where it is not drawn.
  Widget? sports(
    BuildContext context,
    VoidCallback focusTabs,
    FocusNode hostNode,
    void Function(IptvSportsFeed feed) onWatch,
  ) => null;

  /// The Movies and shows tab: Keith's IPTV VOD catalogue as posters. Null where it is not drawn.
  Widget? vod(BuildContext context, VoidCallback focusTabs, FocusNode hostNode) => null;

  /// Lets the actions release what they hold when the page goes.
  void dispose() {}
}

class AppNgLiveTvActions extends NgLiveTvActions {
  AppNgLiveTvActions(this.host);

  final LiveTvActionsMixin<NgLiveTvScreen> host;
  AppNgRecordingsSource? _recordingsSource;

  @override
  Future<void> tune(BuildContext context, LiveTvChannel channel, List<LiveTvChannel> channels) =>
      host.tuneChannel(channel);

  @override
  void showProgram(
    BuildContext context,
    LiveTvChannel channel,
    LiveTvProgram program,
    ValueChanged<bool> onRecording,
  ) => unawaited(
    host.showProgramDetails(
      program: program,
      channel: channel,
      posterThumb: program.thumb,
      posterServerId: channel.serverId,
      onRecordingStateChanged: onRecording,
    ),
  );

  @override
  void search(
    BuildContext context,
    List<LiveTvChannel> channels,
    void Function(LiveTvChannel) onChannel,
    void Function(LiveTvChannel, LiveTvProgram) onProgram,
  ) {
    unawaited(
      showNgGuideSearch(
        context,
        channels: channels,
        loadPrograms: appNgGuideLoader(
          multiServer: context.read<MultiServerProvider>(),
          repository: context.read<IptvSourceRepository>(),
          profileId: context.read<ActiveProfileProvider>().activeId,
          channels: channels,
        ),
        onChannel: onChannel,
        onProgram: onProgram,
      ),
    );
  }

  @override
  void reorderFavorites(BuildContext context, NgLiveTvSource source) {
    unawaited(
      showNgReorderFavorites(
        context,
        favorites: List.of(source.favoriteChannels),
        channelMap: source.favoriteChannelMap,
        onReorder: source.applyFavoriteOrder,
        onRemove: source.removeFavorite,
      ),
    );
  }

  @override
  void openClassic(BuildContext context) => unawaited(
    Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: LiveTvScreen()))),
  );

  @override
  void openIptvSources(BuildContext context) {
    final profile = context.read<ActiveProfileProvider>().activeId;
    unawaited(
      Navigator.of(
        context,
      ).push<void>(MaterialPageRoute<void>(builder: (_) => IptvSourcesSettingsScreen(profileId: profile))),
    );
  }

  @override
  void openVod(BuildContext context) {
    final profile = context.read<ActiveProfileProvider>().activeId;
    if (profile == null) return;
    unawaited(
      Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => IptvVodScreen(profileId: profile))),
    );
  }

  @override
  Future<IptvSportsFeed?> openSports(BuildContext context) {
    final profile = context.read<ActiveProfileProvider>().activeId;
    if (profile == null) return Future.value();
    return Navigator.of(
      context,
    ).push<IptvSportsFeed>(MaterialPageRoute(builder: (_) => IptvSportsScreen(profileId: profile)));
  }

  @override
  void openOnNow(BuildContext context, LiveTvHubEntry entry, List<LiveTvChannel> channels) {
    final channel = host.findChannelForProgram(entry.program);
    if (entry.program.isCurrentlyAiring && channel != null) {
      unawaited(host.tuneChannel(channel));
    } else if (entry.metadata.isShow && serverIdOrNull(entry.metadata.serverId) != null) {
      unawaited(
        Navigator.of(context).push<void>(
          MaterialPageRoute<void>(
            builder: (_) => NgShowSchedule(
              showTitle: entry.metadata.displayTitle,
              serverId: entry.metadata.serverId!,
              channels: channels,
            ),
          ),
        ),
      );
    } else {
      sheetOnNow(context, entry, channels);
    }
  }

  @override
  void sheetOnNow(BuildContext context, LiveTvHubEntry entry, List<LiveTvChannel> channels) => unawaited(
    host.showProgramDetails(
      program: entry.program,
      channel: host.findChannelForProgram(entry.program),
      posterThumb: entry.metadata.grandparentThumbPath ?? entry.metadata.thumbPath,
      posterServerId: entry.metadata.serverId,
    ),
  );

  @override
  Widget? recordings(BuildContext context, VoidCallback focusTabs, FocusNode hostNode) {
    final source = _recordingsSource ??= AppNgRecordingsSource(
      multiServer: context.read<MultiServerProvider>(),
      profiles: context.read<ActiveProfileProvider>(),
      repository: context.read<IptvSourceRepository>(),
      is24Hour: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return NgRecordings(source: source, onUp: focusTabs, hostNode: hostNode);
  }

  @override
  Future<void> reloadRecordings() async => _recordingsSource?.reload();

  AppNgSportsSource? _sportsSource;

  @override
  Widget? sports(
    BuildContext context,
    VoidCallback focusTabs,
    FocusNode hostNode,
    void Function(IptvSportsFeed feed) onWatch,
  ) {
    final profiles = context.read<ActiveProfileProvider>();
    final profile = profiles.activeId;
    if (profile == null) return null;
    if (_sportsSource?.profileId != profile) {
      _sportsSource?.dispose();
      _sportsSource = AppNgSportsSource(
        repository: context.read<IptvSourceRepository>(),
        profiles: profiles,
        profileId: profile,
      );
    }
    return NgSports(source: _sportsSource!, onUp: focusTabs, onWatch: onWatch, hostNode: hostNode);
  }

  @override
  Widget? vod(BuildContext context, VoidCallback focusTabs, FocusNode hostNode) {
    final profile = context.read<ActiveProfileProvider>().activeId;
    if (profile == null) return null;
    return NgVodHost(key: ValueKey('ng-vod-$profile'), profileId: profile, onUp: focusTabs, hostNode: hostNode);
  }

  @override
  void dispose() {
    _recordingsSource?.dispose();
    _recordingsSource = null;
    _sportsSource?.dispose();
    _sportsSource = null;
  }
}

enum NgLtvTab { guide, onNow, recordings, vod, sports }

/// The NG Live TV page (`liv-01`): Live TV and the channel count, tabs, Search Live TV and More, and the Guide.
/// Nothing Keith's Live TV did is gone. The live player, the programme sheet, What's On, Recordings and the IPTV
/// screens are still his and are opened from here; More leads to reload, go to a day and time, favourites,
/// channel groups, recording rules, IPTV sources and the classic Live TV screen.
class NgLiveTvScreen extends StatefulWidget {
  const NgLiveTvScreen({
    super.key,
    this.source,
    this.onNowSource,
    this.actions,
    this.showClock = true,
    this.initialTab = NgLtvTab.guide,
  });

  final NgLiveTvSource? source;
  final NgOnNowSource? onNowSource;
  final NgLiveTvActions? actions;
  final bool showClock;
  final NgLtvTab initialTab;

  @override
  State<NgLiveTvScreen> createState() => NgLiveTvScreenState();
}

class NgLiveTvScreenState extends State<NgLiveTvScreen>
    with FocusableTab, ManualRefreshable, LiveTvActionsMixin<NgLiveTvScreen> {
  static const double _tabsTop = 70;
  static const double _contentTop = 116;

  late NgLiveTvSource _source;
  bool _ownsSource = false;
  late NgLiveTvActions _actions;
  NgOnNowSource? _onNow;
  bool _ownsOnNow = false;
  final GlobalKey<NgOnNowState> _onNowKey = GlobalKey<NgOnNowState>();
  late NgLtvTab _tab = widget.initialTab;
  final GlobalKey<NgGuideState> _guideKey = GlobalKey<NgGuideState>();
  final Map<NgLtvTab, FocusNode> _tabNodes = {for (final t in NgLtvTab.values) t: FocusNode(debugLabel: 'ltv-tab-$t')};
  final FocusNode _searchNode = FocusNode(debugLabel: 'ltv-search');
  final FocusNode _moreNode = FocusNode(debugLabel: 'ltv-more');
  final FocusNode _guideNode = FocusNode(debugLabel: 'ltv-guide-node');
  final FocusNode _hostedNode = FocusNode(debugLabel: 'ltv-hosted');
  final List<VoidCallback> _removeSteps = [];
  bool _stepsAdded = false;
  bool _onChannel = false;
  bool _focusGuideWhenReady = false;

  @override
  List<LiveTvChannel> get liveTvChannels => _source.allChannels;

  @override
  void initState() {
    super.initState();
    _actions = widget.actions ?? AppNgLiveTvActions(this);
    if (widget.source != null) {
      _source = widget.source!;
    } else {
      _ownsSource = true;
      _source = AppNgLiveTvSource(
        multiServer: context.read<MultiServerProvider>(),
        profiles: context.read<ActiveProfileProvider>(),
        iptv: context.read<IptvSourceRepository>(),
        favoritesOnlyDefault: context.settingsRead(SettingsService.liveTvDefaultFavorites),
      );
      unawaited(_source.loadChannels());
    }
    _source.notify = _message;
    _source.addListener(_changed);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_stepsAdded) return;
    _stepsAdded = true;
    final ladder = NgBackLadderScope.maybeOf(context);
    if (ladder == null) return;
    _removeSteps
      ..add(
        ladder.add(
          NgBackStep(
            rung: NgBackRung.returnToFirstRegion,
            isActive: () => _guideNode.hasFocus || _hostedNode.hasFocus,
            run: () => _tabNodes[_tab]!.requestFocus(),
            debugLabel: 'live tv content to tabs',
          ),
        ),
      )
      ..add(
        ladder.add(
          NgBackStep(
            rung: NgBackRung.focusRail,
            isActive: () => _tabNodes.values.any((n) => n.hasFocus) || _searchNode.hasFocus || _moreNode.hasFocus,
            run: () => MainScreenFocusScope.focusSidebarOf(context),
            debugLabel: 'live tv header to rail',
          ),
        ),
      );
  }

  @override
  void dispose() {
    for (final remove in _removeSteps) {
      remove();
    }
    _source.removeListener(_changed);
    _source.notify = null;
    if (_ownsSource) _source.dispose();
    if (widget.actions == null) _actions.dispose();
    if (_ownsOnNow) _onNow?.dispose();
    for (final n in _tabNodes.values) {
      n.dispose();
    }
    _searchNode.dispose();
    _moreNode.dispose();
    _guideNode.dispose();
    _hostedNode.dispose();
    super.dispose();
  }

  void _changed() {
    if (!mounted) return;
    setState(() {});
    if (_focusGuideWhenReady && !_source.loading && _tab == NgLtvTab.guide) {
      _focusGuideWhenReady = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _guideKey.currentState?.focusContent();
      });
    }
  }

  void _message(String text, {bool error = false}) {
    if (!mounted) return;
    if (error) {
      showErrorSnackBar(context, text);
    } else {
      showSnackBar(context, text);
    }
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || event.logicalKey != LogicalKeyboardKey.arrowLeft) return KeyEventResult.ignored;
    final moved = FocusManager.instance.primaryFocus?.focusInDirection(TraversalDirection.left) ?? false;
    if (!moved) MainScreenFocusScope.focusSidebarOf(context);
    return KeyEventResult.handled;
  }

  @override
  void focusActiveTabIfReady() {
    if (_tab == NgLtvTab.guide) {
      if (_source.loading) {
        _focusGuideWhenReady = true;
        _tabNodes[_tab]!.requestFocus();
      } else if (_guideKey.currentState != null) {
        _guideKey.currentState!.focusContent();
      } else {
        _tabNodes[_tab]!.requestFocus();
      }
    } else {
      _tabNodes[_tab]!.requestFocus();
    }
  }

  @override
  void manualRefresh() => unawaited(_reload());

  Future<void> _reload() async {
    if (_tab == NgLtvTab.recordings) {
      await _actions.reloadRecordings();
      return;
    }
    await _source.reloadGuide();
  }

  void _focusTabs() => _tabNodes[_tab]!.requestFocus();

  List<NgLtvTab> get _tabs => [
    NgLtvTab.guide,
    if (_source.showsWhatsOn) NgLtvTab.onNow,
    if (_source.showsRecordings) NgLtvTab.recordings,
    if (_source.hasIptvVod) NgLtvTab.vod,
    if (_source.hasIptvSources) NgLtvTab.sports,
  ];

  NgOnNowSource _appOnNow() {
    _ownsOnNow = true;
    return AppNgOnNowSource(context.read<MultiServerProvider>());
  }

  // ---- Commands ----

  void _tune(LiveTvChannel channel) => unawaited(_actions.tune(context, channel, _source.allChannels));

  void _program(LiveTvChannel channel, LiveTvProgram program) =>
      _actions.showProgram(context, channel, program, (scheduled) => _source.recordingStateChanged(program, scheduled));

  void _search() {
    _actions.search(
      context,
      _source.allChannels,
      (channel) => _jump(channel),
      (channel, program) => _jump(channel, program: program),
    );
  }

  /// A search result: open the guide on its row, dropping a filter that would hide it.
  void _jump(LiveTvChannel channel, {LiveTvProgram? program}) {
    if (_source.favoritesOnly && !_source.isFavorite(channel)) _source.setFavoritesOnly(false);
    if (_source.activeGroupId != null && !_source.channels.contains(channel)) _source.setGroup(null);
    setState(() => _tab = NgLtvTab.guide);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => unawaited(_guideKey.currentState?.jumpTo(channel, program: program)),
    );
  }

  Future<void> _openSports() async {
    final feed = await _actions.openSports(context);
    if (!mounted) return;
    if (feed == null) {
      _tabNodes[NgLtvTab.sports]!.requestFocus();
      return;
    }
    _jump(feed.channel, program: feed.program);
  }

  String _dayLabel(DateTime day) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(day.year, day.month, day.day);
    if (target == today) return t.liveTv.today;
    if (target == DateTime(today.year, today.month, today.day + 1)) return t.liveTv.tomorrow;
    return DateFormat('EEEE', LocalePreferences.formattingLocaleName).format(target);
  }

  /// Keith's day picker then his time-of-day slots, as two choice dialogs.
  Future<void> _goToTime() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final days = [for (var i = 0; i < 8; i++) DateTime(today.year, today.month, today.day + i)];
    final pick = await showNgChoiceDialog<DateTime?>(
      context,
      title: t.ng.b7.livetv.goToTitle,
      options: [(null, t.liveTv.now), for (final day in days) (day, _dayLabel(day))],
    );
    if (!mounted) return;
    if (pick == null) {
      await _guideKey.currentState?.goNow();
      return;
    }
    final slots = <(int, String)>[
      (0, t.liveTv.midnight),
      (2, t.liveTv.overnight),
      (6, t.liveTv.morning),
      (12, t.liveTv.daytime),
      (18, t.liveTv.evening),
      (22, t.liveTv.lateNight),
    ];
    final hour = await showNgChoiceDialog<int>(
      context,
      title: _dayLabel(pick),
      options: [for (final s in slots) (s.$1, s.$2)],
    );
    if (!mounted) return;
    await _source.setWindow(DateTime(pick.year, pick.month, pick.day, hour ?? _source.windowStart.hour));
    if (mounted) _guideKey.currentState?.focusContent();
  }

  Future<void> _more() async {
    final d = t.ng.b7.livetv;
    final onGuide = _tab != NgLtvTab.recordings;
    final options = <(String, String)>[
      ('reload', onGuide ? t.liveTv.reloadGuide : t.common.refresh),
      if (_tab == NgLtvTab.guide) ('goto', d.moreGoTo),
      if (_tab == NgLtvTab.guide) ('now', t.liveTv.now),
      if (onGuide) ('favorites', _source.favoritesOnly ? d.moreAllChannels : d.moreFavoritesOnly),
      if (onGuide && _source.canReorderFavorites) ('reorder', t.liveTv.reorderFavorites),
      if (onGuide && _source.groups.isNotEmpty) ('group', t.iptv.channelGroup),
      if (_tab == NgLtvTab.recordings && _source.canProcessRules) ('rules', t.liveTv.processRecordingRules),
      if (_source.hasIptvSources) ('iptv', d.moreIptv),
      ('classic', d.moreClassic),
    ];
    final pick = await showNgChoiceDialog<String>(context, title: d.title, options: options);
    if (!mounted || pick == null) {
      if (mounted) _moreNode.requestFocus();
      return;
    }
    switch (pick) {
      case 'reload':
        unawaited(_reload());
      case 'goto':
        await _goToTime();
      case 'now':
        await _guideKey.currentState?.goNow();
      case 'favorites':
        _source.setFavoritesOnly(!_source.favoritesOnly);
      case 'reorder':
        _actions.reorderFavorites(context, _source);
      case 'group':
        await _pickGroup();
      case 'rules':
        await _source.processRecordingRules();
        await _actions.reloadRecordings();
      case 'iptv':
        _actions.openIptvSources(context);
      case 'classic':
        _actions.openClassic(context);
    }
    if (mounted && pick != 'goto') _moreNode.requestFocus();
  }

  Future<void> _pickGroup() async {
    final picked = await showNgChoiceDialog<String>(
      context,
      title: t.iptv.channelGroup,
      current: _source.activeGroupId ?? '',
      options: [('', t.libraries.all), for (final g in _source.groups) (g.id, g.label)],
    );
    if (!mounted || picked == null) return;
    _source.setGroup(picked);
    setState(() => _tab = NgLtvTab.guide);
  }

  // ---- Pieces ----

  String _tabLabel(NgLtvTab tab) {
    final d = t.ng.b7.livetv;
    return switch (tab) {
      NgLtvTab.guide => d.tabGuide,
      NgLtvTab.onNow => d.tabOnNow,
      NgLtvTab.recordings => d.tabRecordings,
      NgLtvTab.vod => d.tabMovies,
      NgLtvTab.sports => d.tabSports,
    };
  }

  List<NgHint> _hints() {
    final d = t.ng.b7.livetv;
    if (_tab == NgLtvTab.recordings) {
      return [('OK', t.ng.s3c.recordings.hintOk), (d.holdOk, t.ng.s3c.recordings.hintHold)];
    }
    if (_tab != NgLtvTab.guide) return const [];
    return _onChannel
        ? [('OK', d.hintOkChannel), (d.holdOk, d.hintHoldChannel), (d.keyPlayPause, d.hintPlayPause)]
        : [('OK', d.hintOkProgram), (d.keyPlayPause, d.hintPlayPause)];
  }

  Widget _content(NgTokens tokens) {
    final d = t.ng.b7.livetv;
    if (_source.loading) return const SizedBox.shrink();
    if (_source.error != null) {
      return Align(
        alignment: Alignment.topLeft,
        child: Padding(
          padding: const EdgeInsets.only(top: 40),
          child: NgStateBlock(
            icon: 'alert',
            kind: NgStateKind.error,
            title: _source.error!,
            actions: [NgPill(label: d.tryAgain, autofocus: true, onPressed: () => unawaited(_source.loadChannels()))],
          ),
        ),
      );
    }
    switch (_tab) {
      case NgLtvTab.guide:
        if (_source.channels.isEmpty) {
          final filtered = _source.totalChannelCount > 0;
          return Align(
            alignment: Alignment.topLeft,
            child: Padding(
              padding: const EdgeInsets.only(top: 40),
              child: NgStateBlock(
                icon: 'live',
                title: filtered ? t.liveTv.noFavoriteChannels : t.liveTv.noChannels,
                body: filtered ? t.liveTv.noFavoriteChannelsHint : null,
                actions: [
                  if (filtered)
                    NgPill(
                      label: t.liveTv.showAllChannels,
                      autofocus: true,
                      onPressed: () {
                        _source.setFavoritesOnly(false);
                        _source.setGroup(null);
                      },
                    ),
                ],
              ),
            ),
          );
        }
        return NgGuide(
          key: _guideKey,
          source: _source,
          focusNode: _guideNode,
          callbacks: NgGuideCallbacks(
            onTune: _tune,
            onProgram: _program,
            onUp: _focusTabs,
            onLeft: () => MainScreenFocusScope.focusSidebarOf(context),
            onFocusChanged: (onChannel) {
              if (_onChannel != onChannel && mounted) setState(() => _onChannel = onChannel);
            },
          ),
        );
      case NgLtvTab.onNow:
        return NgOnNow(
          key: _onNowKey,
          source: _onNow ??= widget.onNowSource ?? _appOnNow(),
          channels: _source.allChannels,
          onOpen: (e) => _actions.openOnNow(context, e, _source.allChannels),
          onSheet: (e) => _actions.sheetOnNow(context, e, _source.allChannels),
          onUp: _focusTabs,
        );
      case NgLtvTab.recordings:
        return _actions.recordings(context, _focusTabs, _hostedNode) ?? const SizedBox.shrink();
      case NgLtvTab.vod:
        return _actions.vod(context, _focusTabs, _hostedNode) ??
            _openBlock(d.vodTitle, d.vodBody, d.openVod, () => _actions.openVod(context));
      case NgLtvTab.sports:
        return _actions.sports(
              context,
              _focusTabs,
              _hostedNode,
              (feed) => _jump(feed.channel, program: feed.program),
            ) ??
            _openBlock(d.sportsTitle, d.sportsBody, d.openSports, () => unawaited(_openSports()));
    }
  }

  Widget _openBlock(String title, String body, String action, VoidCallback onOpen) => Align(
    alignment: Alignment.topLeft,
    child: Padding(
      padding: const EdgeInsets.only(top: 40),
      child: NgStateBlock(
        icon: 'live',
        title: title,
        body: body,
        actions: [NgPill(label: action, onPressed: onOpen, focusNode: _hostedNode)],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final tokens = NgTokens.of(context);
    final d = t.ng.b7.livetv;
    final left = tokens.contentLeft - tokens.railRestWidth;
    final tabs = _tabs;
    if (!tabs.contains(_tab)) _tab = NgLtvTab.guide;
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _onKey,
      child: FocusTraversalGroup(
        policy: ReadingOrderTraversalPolicy(),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned(
              left: left,
              top: 20,
              right: tokens.contentRightInset + (widget.showClock ? 78.0 : 0.0),
              child: NgPageTitle(
                d.title,
                count: _source.loading || _source.totalChannelCount == 0
                    ? null
                    : d.channelCount(n: _source.totalChannelCount),
              ),
            ),
            if (widget.showClock)
              Positioned(
                top: 27,
                right: tokens.contentRightInset,
                child: SystemClock(
                  style: tokens
                      .text(13, 18, const Color(0xFFE2E8F0), weight: FontWeight.w600)
                      .copyWith(
                        shadows: const [Shadow(color: Color(0xBF000000), blurRadius: 8, offset: Offset(0, 1))],
                      ),
                ),
              ),
            Positioned(
              left: left,
              top: _tabsTop,
              right: tokens.contentRightInset,
              child: Row(
                children: [
                  for (final tab in tabs) ...[
                    NgTab(
                      label: _tabLabel(tab),
                      chosen: tab == _tab,
                      focusNode: _tabNodes[tab],
                      onSelected: () => setState(() => _tab = tab),
                    ),
                    const SizedBox(width: 18),
                  ],
                  const Spacer(),
                  NgPill(label: d.search, icon: 'search', focusNode: _searchNode, onPressed: _search),
                  const SizedBox(width: 10),
                  NgPill(label: d.more, focusNode: _moreNode, onPressed: () => unawaited(_more())),
                ],
              ),
            ),
            Positioned(
              left: left,
              right: tokens.contentRightInset,
              top: _contentTop,
              bottom: 52,
              child: _content(tokens),
            ),
            if (_hints().isNotEmpty)
              Positioned(
                left: left,
                bottom: 22,
                child: IgnorePointer(child: NgKeyHints(_hints())),
              ),
          ],
        ),
      ),
    );
  }
}
