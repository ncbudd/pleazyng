import 'dart:async';

import 'package:flutter/material.dart';

import '../../../media/media_item.dart';
import '../../../media/media_kind.dart';
import '../../../navigation/ui_hooks.dart';
import '../../core/detail/ng_detail_app_source.dart';
import '../../core/detail/ng_detail_controller.dart';
import '../debug/ng_legacy_detector.dart';
import 'ng_detail_actions.dart';
import 'ng_movie_page.dart';
import 'ng_show_page.dart';

/// The kinds the NG detail page draws; everything else keeps the existing screen.
bool ngDetailHandles(MediaItem item) => item.kind == MediaKind.movie || item.kind == MediaKind.show;

/// [UiHooks.detailRoute] for the new TV UI: the NG movie or show page in a fade route, or null (the existing
/// screen) for other kinds and for offline (downloaded) items.
PageRoute<bool>? buildNgDetailRoute(DetailRouteRequest request) {
  if (request.isOffline || !ngDetailHandles(request.metadata)) return null;
  return PageRouteBuilder<bool>(
    opaque: true,
    settings: const RouteSettings(name: 'ng-detail'),
    pageBuilder: (_, _, _) => NgDetailPage(
      item: request.metadata,
      initialSeasonId: request.initialSeasonId,
      initialSeasonIndex: request.initialSeasonIndex,
    ),
    transitionsBuilder: (_, animation, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Curves.easeOutCubic, reverseCurve: Curves.easeInCubic),
      child: child,
    ),
    transitionDuration: const Duration(milliseconds: 300),
    reverseTransitionDuration: const Duration(milliseconds: 300),
  );
}

/// The NG title page: owns the controller, loads it, and pops with whether the watched state changed (the
/// contract of the existing detail route).
class NgDetailPage extends StatefulWidget {
  const NgDetailPage({
    super.key,
    required this.item,
    this.source,
    this.actions = const AppDetailActions(),
    this.initialSeasonId,
    this.initialSeasonIndex,
  });

  final MediaItem item;
  final String? initialSeasonId;
  final int? initialSeasonIndex;

  /// Replaces the app's media clients (tests).
  final NgDetailSource? source;
  final NgDetailActions actions;

  @override
  State<NgDetailPage> createState() => _NgDetailPageState();
}

class _NgDetailPageState extends State<NgDetailPage> {
  late final NgDetailController _controller = NgDetailController(
    item: widget.item,
    source: widget.source ?? AppDetailSource.of(context),
    initialSeasonId: widget.initialSeasonId,
    initialSeasonIndex: widget.initialSeasonIndex,
  );
  late bool _watchedAtOpen;

  @override
  void initState() {
    super.initState();
    _watchedAtOpen = _controller.watched;
    unawaited(_controller.load());
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope<bool>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        Navigator.of(context).pop(_controller.watched != _watchedAtOpen);
      },
      child: _controller.isShow
          ? NgSurface(
              name: 'detail-show',
              child: NgShowPage(controller: _controller, actions: widget.actions),
            )
          : NgSurface(
              name: 'detail-movie',
              child: NgMoviePage(controller: _controller, actions: widget.actions),
            ),
    );
  }
}
