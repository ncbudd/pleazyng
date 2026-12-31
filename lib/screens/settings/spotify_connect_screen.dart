import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:provider/provider.dart';

import '../../focus/focusable_text_field.dart';
import '../../i18n/strings.g.dart';
import '../../profiles/active_profile_provider.dart';
import '../../services/music/spotify_connect.dart';
import '../../widgets/app_icon.dart';
import '../../widgets/focusable_list_tile.dart';
import '../../widgets/focused_scroll_scaffold.dart';

class SpotifyConnectScreen extends StatefulWidget {
  const SpotifyConnectScreen({super.key, this.connect = SpotifyConnect.new});
  final SpotifyConnect Function(String token) connect;

  @override
  State<SpotifyConnectScreen> createState() => _SpotifyConnectScreenState();
}

class _SpotifyConnectScreenState extends State<SpotifyConnectScreen> {
  final _token = TextEditingController();
  final _query = TextEditingController();
  String? _profile;
  SpotifyConnect? _session;
  SpotifyDevice? _selected;
  List<SpotifyDevice> _devices = [];
  List<SpotifyTrack>? _tracks;
  bool _busy = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final profile = context.watch<ActiveProfileProvider?>()?.activeId;
    if (profile != _profile) {
      _reset();
      _profile = profile;
    }
  }

  void _reset() {
    _session?.close();
    _session = null;
    _selected = null;
    _devices = [];
    _tracks = null;
    _busy = false;
    _error = null;
    _query.clear();
    _token.clear();
  }

  @override
  void dispose() {
    _session?.close();
    _token.dispose();
    _query.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function(SpotifyConnect) work) async {
    final session = _session;
    if (session == null || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await work(session);
    } on SpotifyFailure catch (error) {
      if (!mounted || _session != session) return;
      if (error == SpotifyFailure.token) {
        _reset();
      } else if (error == SpotifyFailure.missing) {
        _selected = null;
        _tracks = null;
        _devices = [];
      }
      setState(() {
        _error = switch (error) {
          SpotifyFailure.token => t.errors.invalidToken,
          SpotifyFailure.denied => t.downloads.syncRuleAccessDenied,
          SpotifyFailure.missing => t.musicDevices.uncertain,
          SpotifyFailure.limited => t.watchTogether.errors.rateLimited,
          SpotifyFailure.unavailable => t.iptv.providerUnavailable,
        };
      });
    } finally {
      if (mounted && _session == session) setState(() => _busy = false);
    }
  }

  void _connect() {
    if (_session != null || _busy) return;
    try {
      _session = widget.connect(_token.text);
      _token.clear();
      _refresh();
    } on SpotifyFailure {
      setState(() => _error = t.errors.invalidToken);
    }
  }

  Future<void> _refresh() => _run((session) async {
    _devices = [];
    _selected = null;
    _tracks = null;
    final devices = await session.devices();
    if (mounted && _session == session) _devices = devices;
  });

  Future<void> _search() => _run((session) async {
    _tracks = null;
    final tracks = await session.search(_query.text);
    if (mounted && _session == session) _tracks = tracks;
  });

  Future<void> _send(SpotifyCommand command, {String? track}) => _run((session) async {
    final device = _selected;
    if (device == null) return;
    await session.command(device.id, command, track: track);
  });

  @override
  Widget build(BuildContext context) {
    final device = _selected;
    return FocusedScrollScaffold(
      title: const Text(SpotifyConnect.name),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.all(16),
          sliver: SliverList.list(
            children: [
              if (_busy) const LinearProgressIndicator(),
              if (_error case final message?)
                Text(message, style: TextStyle(color: Theme.of(context).colorScheme.error)),
              if (_session == null) ...[
                Text('${SpotifyConnect.plan} · ${t.ng.s3.onb.accessToken}'),
                const SelectableText(SpotifyConnect.scopes),
                const SizedBox(height: 16),
                FocusableTextField(
                  controller: _token,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(labelText: t.ng.s3.onb.accessToken),
                  textInputAction: TextInputAction.done,
                  onSubmitted: (_) => _connect(),
                ),
                FilledButton(onPressed: _connect, child: Text(t.common.connect)),
              ] else ...[
                Wrap(
                  spacing: 12,
                  children: [
                    TextButton(
                      onPressed: _busy ? null : _refresh,
                      child: Text(device == null ? t.common.refresh : t.musicDevices.playOn),
                    ),
                    TextButton(onPressed: () => setState(_reset), child: Text(t.common.disconnect)),
                  ],
                ),
                if (device == null) ...[
                  if (!_busy && _devices.isEmpty && _error == null) Text(t.messages.noResultsFound),
                  for (final item in _devices)
                    FocusableListTile(
                      title: Text(item.name),
                      subtitle: Text(item.type),
                      leading: AppIcon(item.active ? Symbols.volume_up_rounded : Symbols.speaker_rounded),
                      onTap: () => setState(() {
                        _selected = item;
                        _tracks = null;
                        _query.clear();
                        _error = null;
                      }),
                    ),
                ] else ...[
                  Text(device.name, style: Theme.of(context).textTheme.titleLarge),
                  Wrap(
                    spacing: 12,
                    children: [
                      for (final control in [
                        (SpotifyCommand.previous, t.music.previousTrack, Symbols.skip_previous_rounded),
                        (SpotifyCommand.play, t.common.play, Symbols.play_arrow_rounded),
                        (SpotifyCommand.pause, t.common.pause, Symbols.pause_rounded),
                        (SpotifyCommand.next, t.music.nextTrack, Symbols.skip_next_rounded),
                      ])
                        IconButton(
                          tooltip: control.$2,
                          onPressed: _busy ? null : () => _send(control.$1),
                          icon: AppIcon(control.$3),
                        ),
                    ],
                  ),
                  FocusableTextField(
                    controller: _query,
                    enabled: !_busy,
                    maxLength: 160,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      labelText: t.common.search,
                      suffixIcon: IconButton(
                        tooltip: t.common.search,
                        icon: const AppIcon(Symbols.search_rounded),
                        onPressed: _busy ? null : _search,
                      ),
                    ),
                    onSubmitted: (_) => _search(),
                  ),
                  if (_tracks?.isEmpty == true) Text(t.messages.noResultsFound),
                  for (final track in _tracks ?? const <SpotifyTrack>[])
                    FocusableListTile(
                      title: Text(track.title),
                      subtitle: Text(track.artist),
                      leading: const AppIcon(Symbols.play_arrow_rounded),
                      onTap: _busy ? null : () => _send(SpotifyCommand.play, track: track.id),
                    ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }
}
