import '../../widgets/app_icon.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import '../../games/romm/romm_controller.dart';
import '../../games/romm/romm_models.dart';
import '../../games/romm/romm_player_proxy.dart';
import '../../games/romm/romm_stream_session.dart';
import '../../games/romm/romm_text.dart';
import '../../i18n/presentation_formats.dart';
import '../../services/gamepad_service.dart';
import '../../services/playback_coordinator.dart';
import '../../utils/snackbar_helper.dart';
import 'romm_web_surface.dart';

import 'romm_session_page.dart';

class RommWebPlayerScreen extends StatefulWidget {
  const RommWebPlayerScreen({
    super.key,
    required this.controller,
    required this.game,
    this.stateId,
    this.saveId,
    this.memoryCardId,
    this.multiplayer = false,
    this.joinContainer,
    this.joinPlatform,
  });
  final RommController controller;
  final RommGame game;
  final int? stateId, saveId, memoryCardId;
  final bool multiplayer;
  final String? joinContainer, joinPlatform;
  @override
  State<RommWebPlayerScreen> createState() => _RommWebPlayerScreenState();
}

class _RommWebPlayerScreenState extends State<RommWebPlayerScreen> {
  RommPlayerProxy? _proxy;
  RommStreamSession? _stream;
  Uri? _url;
  String _error = '';
  bool _busy = true, _closing = false, _canPop = false, _controls = false;
  bool _exitPrompt = false, _retrying = false, _retiring = false;
  final _web = GlobalKey<RommWebSurfaceState>();
  bool get _live => mounted && widget.controller.current && widget.controller.hasConnection(widget.game.connectionId);
  @override
  void initState() {
    super.initState();
    widget.controller.retainPlayer(this, widget.game.connectionId);
    widget.controller.addListener(_sessionChanged);
    // Native gamepad events must not navigate the library behind the webview.
    GamepadService.instance.registerWorkspaceInputHandler(this, (_) {}, onReset: (_) {});
    GamepadService.instance.setWorkspaceInputOwner(this);
    unawaited(_start());
  }

  void _sessionChanged() {
    if (!_live && !_retiring) {
      _retiring = true;
      GamepadService.instance.releaseWorkspaceInputOwner(this);
      unawaited(_proxy?.close());
      _stream?.dispose();
      _stream = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) {
          return;
        }
        final route = ModalRoute.of(context);
        if (route?.isActive == true) {
          route!.navigator?.removeRoute(route);
        }
      });
    }
  }

  Future<void> _start() async {
    try {
      await PlaybackCoordinator.instance.claimVideo();
      if (!mounted || !context.mounted || !_live) {
        return;
      }
      final api = await widget.controller.client(widget.game.connectionId);
      if (!mounted || !context.mounted || !_live) {
        return;
      }
      final stream = _stream = RommStreamSession(api, () => _live);
      stream.addListener(_streamChanged);
      if (widget.joinContainer != null) {
        await stream.join(widget.joinPlatform!, widget.joinContainer!);
      } else {
        try {
          await stream.start(
            widget.game,
            stateId: widget.stateId,
            saveId: widget.saveId,
            memoryCardId: widget.memoryCardId,
            multiplayer: widget.multiplayer,
          );
        } on RommFailure catch (failure) {
          if (failure.status != 428 || !mounted || !_live) {
            rethrow;
          }
          GamepadService.instance.releaseWorkspaceInputOwner(this);
          final choice = await rommDialog<String>(
            context: context,
            controller: widget.controller,
            connectionId: widget.game.connectionId,
            builder: (dialog) => AlertDialog(
              title: Text(rommText(dialog, 'memoryCard')),
              content: Text(rommText(dialog, failure.code)),
              actions: [
                TextButton(onPressed: () => Navigator.pop(dialog), child: Text(rommText(dialog, 'cancel'))),
                TextButton(
                  onPressed: () => Navigator.pop(dialog, 'discard'),
                  child: Text(rommText(dialog, 'discardContainerCard')),
                ),
                if (failure.code != 'romm.cardUnreadable')
                  FilledButton(
                    onPressed: () => Navigator.pop(dialog, 'adopt'),
                    child: Text(rommText(dialog, 'adoptCard')),
                  ),
              ],
            ),
          );
          if (!_live || choice == null) {
            throw const RommFailure('romm.cancelled');
          }
          GamepadService.instance.setWorkspaceInputOwner(this);
          await stream.start(
            widget.game,
            stateId: widget.stateId,
            saveId: widget.saveId,
            memoryCardId: widget.memoryCardId,
            multiplayer: widget.multiplayer,
            cardImport: choice,
          );
        }
      }
      if (mounted && context.mounted && _live) {
        await _streamChanged();
      }
      if (mounted && context.mounted && _live) {
        try {
          await widget.controller.played(widget.game);
        } catch (_) {
          /* best-effort: Metadata persistence does not stop the player. */
        }
      }
    } catch (error) {
      if (mounted && context.mounted && _live) {
        setState(() {
          _error = error is RommFailure ? error.code : 'romm.connectionFailed';
          _busy = false;
        });
      }
    }
  }

  Future<RommPlayerProxy> _openProxy({required Uri upstream, required String owner}) async {
    for (var attempt = 0; attempt < 12; attempt++) {
      if (!mounted || !context.mounted || !_live) {
        throw const RommFailure('romm.cancelled');
      }
      RommPlayerProxy candidate;
      try {
        candidate = await RommPlayerProxy.start(
          upstream: upstream,
          port: attempt == 0 ? widget.controller.roomOrigins.browserPorts[owner] ?? 0 : 0,
          current: () => _live,
        );
      } on SocketException {
        if (attempt == 0) {
          continue;
        }
        rethrow;
      }
      try {
        if (!mounted || !context.mounted || !_live) {
          throw const RommFailure('romm.cancelled');
        }
        if (await widget.controller.roomOrigins.rememberBrowserPort(owner, candidate.origin.port)) {
          return candidate;
        }
      } catch (_) {
        await candidate.close();
        rethrow;
      }
      await candidate.close();
    }
    throw const RommFailure('romm.connectionFailed');
  }

  bool _openingRoom = false;
  Future<void> _retry() async {
    if (!_live || _retrying || _closing || _openingRoom) {
      return;
    }
    _retrying = true;
    try {
      final proxy = _proxy;
      _proxy = null;
      setState(() {
        _url = null;
        _busy = true;
        _error = '';
      });
      await proxy?.close();
      if (!mounted || !context.mounted || !_live) {
        return;
      }
      if (_stream?.active == true) {
        await _stream!.poll();
        await _streamChanged();
      } else {
        _stream?.dispose();
        _stream = null;
        await _start();
      }
    } catch (_) {
      if (mounted && context.mounted && _live) {
        setState(() {
          _error = 'romm.connectionFailed';
          _busy = false;
        });
      }
    } finally {
      _retrying = false;
    }
  }

  Future<void> _streamChanged() async {
    final stream = _stream;
    if (!_live || stream == null) {
      return;
    }
    if (stream.error.isNotEmpty) {
      setState(() {
        _error = stream.error;
        _busy = false;
      });
    }
    if (!stream.active) {
      final proxy = _proxy;
      _proxy = null;
      setState(() {
        _url = null;
        _busy = false;
      });
      await proxy?.close();
      return;
    }
    if (stream.room == null || _proxy != null || _openingRoom) {
      return;
    }
    _openingRoom = true;
    try {
      final room = stream.room!;
      // Isolate each room from other connected servers and their browser data.
      final owner = '${widget.game.connectionId}:room:${sha256.convert(utf8.encode(room.origin))}';
      final proxy = await _openProxy(
        upstream: room.replace(path: '/', query: null),
        owner: owner,
      );
      if (!_live || !identical(stream, _stream) || !stream.active || stream.room != room) {
        await proxy.close();
        return;
      }
      _proxy = proxy;
      setState(() {
        _url = proxy.bootstrap('${room.path}${room.hasQuery ? '?${room.query}' : ''}');
        _busy = false;
        _error = '';
      });
    } catch (_) {
      if (mounted && context.mounted && _live) {
        setState(() {
          _error = 'romm.connectionFailed';
          _busy = false;
        });
      }
    } finally {
      _openingRoom = false;
    }
  }

  Future<void> _finish(bool save) async {
    if (_closing || !_live) {
      return;
    }
    setState(() {
      _closing = true;
      _error = '';
    });
    try {
      if (_stream != null) {
        await _stream!.finish(save: save);
      }
      if (!mounted || !context.mounted || !_live) {
        return;
      }
      setState(() => _canPop = true);
      Navigator.pop(context);
    } catch (error) {
      if (mounted && context.mounted && _live) {
        setState(() => _error = error is RommFailure ? error.code : 'romm.saveFailed');
      }
    } finally {
      if (mounted && context.mounted && _live) {
        setState(() => _closing = false);
      }
    }
  }

  Future<void> _askExit() async {
    if (_closing || _exitPrompt || !_live) {
      return;
    }
    _exitPrompt = true;
    GamepadService.instance.releaseWorkspaceInputOwner(this);
    try {
      await _web.currentState?.visible(false).catchError((_) {});
      if (!mounted || !context.mounted || !_live) {
        return;
      }
      final result = await rommDialog<String>(
        context: context,
        controller: widget.controller,
        connectionId: widget.game.connectionId,
        builder: (dialog) => AlertDialog(
          title: Text(rommText(dialog, 'exitConfirm')),
          content: Text(rommText(dialog, _stream?.owned == true ? 'saveExitHelp' : 'close')),
          actions: [
            TextButton(onPressed: () => Navigator.pop(dialog), child: Text(rommText(dialog, 'continue'))),
            TextButton(
              onPressed: () => Navigator.pop(dialog, 'discard'),
              child: Text(rommText(dialog, _stream?.owned == true ? 'exitWithoutSaving' : 'close')),
            ),
            if (_stream?.owned == true)
              FilledButton(
                onPressed: () => Navigator.pop(dialog, 'save'),
                child: Text(rommText(dialog, 'saveAndExit')),
              ),
          ],
        ),
      );
      if (!mounted || !context.mounted || !_live) {
        return;
      }
      if (result != null) {
        await _finish(result == 'save');
      }
    } finally {
      _exitPrompt = false;
      if (mounted && context.mounted && _live && !_canPop) {
        await _web.currentState?.visible(true).catchError((_) {});
        GamepadService.instance.setWorkspaceInputOwner(this);
      }
    }
  }

  Future<void> _command(String action, Map<String, Object?> body) async {
    try {
      await _stream!.command(action, body);
    } catch (error) {
      if (mounted && context.mounted && _live) {
        showErrorSnackBar(context, rommText(context, error is RommFailure ? error.code : 'connectionFailed'));
      }
    }
  }

  @override
  void dispose() {
    widget.controller.releasePlayer(this);
    widget.controller.removeListener(_sessionChanged);
    GamepadService.instance.unregisterWorkspaceInputHandler(this);
    _stream?.dispose();
    unawaited(_proxy?.close());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final stream = _stream;
    final config = widget.controller.capabilities[widget.game.connectionId]?.streams
        .where((s) => s['platform'] == stream?.platform)
        .firstOrNull;
    final cap = rommMap(config?['capabilities']);
    return PopScope(
      canPop: _canPop,
      onPopInvokedWithResult: (popped, _) {
        if (!popped) {
          unawaited(_askExit());
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(isolateDisplayText(widget.game.name), maxLines: 1, overflow: TextOverflow.ellipsis),
          leading: IconButton(
            onPressed: _closing ? null : _askExit,
            tooltip: rommText(context, 'close'),
            icon: const AppIcon(Symbols.arrow_back_rounded),
          ),
          actions: [
            IconButton(
              onPressed: () => setState(() => _controls = !_controls),
              tooltip: rommText(context, 'controls'),
              icon: const AppIcon(Symbols.sports_esports_rounded),
            ),
          ],
        ),
        body: Column(
          children: [
            if (_busy || _closing) const LinearProgressIndicator(),
            if (_error.isNotEmpty)
              MaterialBanner(
                content: Text(rommText(context, _error)),
                actions: [
                  TextButton(onPressed: _retrying || _closing ? null : _retry, child: Text(rommText(context, 'retry'))),
                ],
              ),
            if (_controls)
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    if (stream?.owned == true && config?['supports_live_states'] == true)
                      for (var slot = 1; slot <= rommInt(cap['max_slots']).clamp(0, 10); slot++) ...[
                        TextButton(
                          onPressed: () => _command('save-state', {'slot': slot}),
                          child: Text('${rommText(context, 'saveState')} $slot'),
                        ),
                        TextButton(
                          onPressed: () => _command('load-state', {'slot': slot}),
                          child: Text('${rommText(context, 'loadState')} $slot'),
                        ),
                      ],
                    if (stream?.owned == true && cap['supports_disc_swap'] == true)
                      for (final file in widget.game.discFiles)
                        TextButton(
                          onPressed: () => _command('swap-disc', {'file_id': file.id}),
                          child: Text('${rommText(context, 'disc')}: ${isolateDisplayText(file.name)}'),
                        ),
                    TextButton(onPressed: _closing ? null : _askExit, child: Text(rommText(context, 'close'))),
                  ],
                ),
              ),
            Expanded(
              child: _url == null
                  ? Center(child: Text(rommText(context, _stream == null ? 'starting' : 'connectingStream')))
                  : RommWebSurface(
                      key: _web,
                      remotePlayer: true,
                      url: _url!,
                      partition: '${widget.controller.profileId}:${widget.game.connectionId}',
                      permits: (uri) => _proxy?.permits(uri) == true,
                      onError: () {
                        if (mounted && context.mounted && _live) {
                          setState(() => _error = 'romm.connectionFailed');
                        }
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
