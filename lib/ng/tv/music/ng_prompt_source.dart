import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../../i18n/strings.g.dart';
import '../../../media/ids.dart';
import '../../../media/media_item.dart';
import '../../../providers/hidden_libraries_provider.dart';
import '../../../providers/multi_server_provider.dart';
import '../../../services/credential_vault.dart';
import '../../../services/music/music_experience.dart';
import '../../../services/music/music_playback_service.dart';
import '../../../services/music/music_prompt_playlist.dart';
import '../../../utils/app_logger.dart';
import '../../../utils/media_server_http_client.dart' show AbortController;
import '../../core/music/ng_prompt_model.dart';

/// The prompt playlist's data over Keith's logic (his `MusicPromptScreen`, move for move): the opt-in provider, the
/// consent, matching the proposals to the library, the choice of copies and saving as a playlist.
class AppNgPromptSource extends ChangeNotifier implements NgPromptSource {
  AppNgPromptSource(this._context) : _experience = _context.read<MusicExperience>();

  final BuildContext _context;
  final MusicExperience _experience;

  @override
  final TextEditingController endpoint = TextEditingController();
  @override
  final TextEditingController model = TextEditingController();
  @override
  final TextEditingController apiKey = TextEditingController();
  @override
  final TextEditingController prompt = TextEditingController();
  @override
  final TextEditingController title = TextEditingController();

  bool _consent = false;
  bool _busy = false;
  bool _saved = false;
  bool _disposed = false;
  String? _error;
  int _revision = 0;
  MusicPromptProvider? _provider;
  AbortController? _abort;
  List<MusicProposalMatch> _matches = [];
  final Map<int, MediaItem> _selected = {};

  void _tick() {
    if (!_disposed) notifyListeners();
  }

  @override
  NgPromptSnapshot get snapshot => NgPromptSnapshot(
    consent: _consent,
    busy: _busy,
    error: _error,
    saved: _saved,
    selectedCount: _selected.length,
    duration: _duration,
    matches: [
      for (var i = 0; i < _matches.length; i++)
        NgPromptMatch(
          title: _matches[i].proposal.title,
          artist: _matches[i].proposal.artist,
          selected: _selected[i]?.globalKey,
          artPath: (_selected[i] ?? _matches[i].candidates.firstOrNull)?.thumbPath,
          serverId: (_selected[i] ?? _matches[i].candidates.firstOrNull)?.serverId,
          candidates: [
            for (final item in _matches[i].candidates)
              (
                key: item.globalKey,
                label: '${item.albumTitle ?? item.displayTitle} · ${item.serverName ?? item.serverId}',
              ),
          ],
        ),
    ],
  );

  Duration? get _duration {
    var ms = 0;
    for (final item in _selected.values) {
      final d = item.durationMs;
      if (d == null) return null;
      ms += d;
    }
    return _selected.isEmpty ? null : Duration(milliseconds: ms);
  }

  List<MediaItem> get _tracks => [for (var i = 0; i < _matches.length; i++) ?_selected[i]];

  @override
  Future<void> load() async {
    final config = await _experience.store.document('prompt', 'provider');
    if (_disposed || config == null) return;
    if (endpoint.text.isEmpty) endpoint.text = config['endpoint'] as String? ?? '';
    if (model.text.isEmpty) model.text = config['model'] as String? ?? '';
    final secret = config['key'] as String?;
    if (secret != null && CredentialVault.isProtected(secret)) {
      final clear = await CredentialVault.reveal(secret);
      if (_disposed) return;
      if (apiKey.text.isEmpty) apiKey.text = clear ?? '';
    }
    _tick();
  }

  @override
  void setConsent(bool on) {
    if (_busy) return;
    _consent = on;
    _tick();
  }

  @override
  void cancel() {
    _revision++;
    _provider?.close();
    _abort?.abort();
    _busy = false;
    _tick();
  }

  @override
  Future<void> generate() async {
    if (!_consent || _busy) return;
    final revision = ++_revision;
    _provider?.close();
    _abort?.abort();
    final abort = _abort = AbortController();
    _busy = true;
    _error = null;
    _saved = false;
    _matches = [];
    _selected.clear();
    _tick();
    try {
      final provider = _provider = MusicPromptProvider(
        endpoint: Uri.parse(endpoint.text.trim()),
        model: model.text.trim(),
        apiKey: apiKey.text.trim(),
      );
      final proposals = await provider.generate(prompt.text, consent: _consent);
      if (_disposed || revision != _revision || !_context.mounted) return;
      final multiServer = _context.read<MultiServerProvider>();
      final hidden = _context.read<HiddenLibrariesProvider>();
      await hidden.ensureInitialized();
      if (_disposed || revision != _revision || !_context.mounted) return;
      final matches = await resolveMusicProposals(
        proposals,
        multiServer.serverManager.visibleOnlineClients.values,
        abort: abort,
        current: (client) =>
            multiServer.serverManager.isServerVisible(client.serverId) &&
            identical(client, multiServer.serverManager.getClient(client.serverId)),
        visible: (item) =>
            item.serverId != null &&
            multiServer.serverManager.isServerVisible(ServerId(item.serverId!)) &&
            !hidden.hiddenLibraryKeys.contains('${item.serverId}:${item.libraryId}'),
      );
      if (_disposed || revision != _revision) return;
      _matches = matches;
      for (var i = 0; i < matches.length; i++) {
        if (matches[i].candidates.length == 1) _selected[i] = matches[i].candidates.single;
      }
      _tick();
      await _experience.store.saveDocument('prompt', 'provider', {
        'endpoint': endpoint.text.trim(),
        'model': model.text.trim(),
        'key': await CredentialVault.protect(apiKey.text.trim()),
      });
    } catch (error) {
      appLogger.w('Prompt playlist failed', error: error);
      if (!_disposed && revision == _revision) _error = t.musicExperience.error;
    } finally {
      if (!_disposed && revision == _revision) {
        _busy = false;
        _tick();
      }
    }
  }

  @override
  void choose(int index, String? key) {
    if (_busy || index < 0 || index >= _matches.length) return;
    _selected.remove(index);
    for (final item in _matches[index].candidates) {
      if (item.globalKey == key) _selected[index] = item;
    }
    _tick();
  }

  @override
  void move(int from, int to) {
    if (_busy || to < 0 || to >= _matches.length || from < 0 || from >= _matches.length) return;
    final match = _matches[from];
    _matches[from] = _matches[to];
    _matches[to] = match;
    final selected = _selected[from], target = _selected[to];
    _selected.remove(from);
    _selected.remove(to);
    if (selected != null) _selected[to] = selected;
    if (target != null) _selected[from] = target;
    _tick();
  }

  @override
  Future<void> play() async {
    final tracks = _tracks;
    if (tracks.isEmpty) return;
    await _experience.music.playFromList(
      tracks: tracks,
      playContext: MusicPlayContext(
        title: title.text.trim().isEmpty ? t.musicTools.prompt : title.text.trim(),
        kind: MusicPlayContextKind.playlist,
      ),
    );
  }

  @override
  Future<void> save(String name) async {
    final tracks = _tracks;
    final clean = name.trim();
    if (tracks.isEmpty || clean.isEmpty || _busy) return;
    title.text = clean;
    _busy = true;
    _error = null;
    _tick();
    try {
      if (tracks.any((t) => t.serverId != tracks.first.serverId)) throw StateError('Mixed servers');
      final client = _experience.clientFor(tracks.first);
      if (client == null) throw StateError('Unavailable server');
      final playlist = await client.createPlaylist(title: clean, items: tracks);
      if (playlist == null) throw StateError('Playlist not saved');
      _saved = true;
    } catch (error) {
      appLogger.w('Prompt playlist could not be saved', error: error);
      _error = t.musicExperience.error;
    } finally {
      _busy = false;
      _tick();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _revision++;
    _provider?.close();
    _abort?.abort();
    for (final c in [endpoint, model, apiKey, prompt, title]) {
      c.dispose();
    }
    super.dispose();
  }
}
