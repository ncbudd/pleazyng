import 'package:flutter/material.dart';

import '../../../navigation/profile_navigation_scope.dart';

/// Calls [onReturn] each time the route this sits in comes back to the top (the player closed over a detail page,
/// a page above it popped), so progress, watched state and Resume read what playback just saved. Does nothing
/// where there is no route observer (tests, previews).
class NgRefreshOnReturn extends StatefulWidget {
  const NgRefreshOnReturn({super.key, required this.onReturn, required this.child});

  final VoidCallback onReturn;
  final Widget child;

  @override
  State<NgRefreshOnReturn> createState() => _NgRefreshOnReturnState();
}

class _NgRefreshOnReturnState extends State<NgRefreshOnReturn> with RouteAware {
  RouteObserver<PageRoute<dynamic>>? _observer;
  PageRoute<dynamic>? _route;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final observer = ProfileNavigationScope.maybeOf(context)?.routeObserver;
    final route = ModalRoute.of(context);
    if (observer == null || route is! PageRoute<dynamic>) return;
    if (route == _route && observer == _observer) return;
    _observer?.unsubscribe(this);
    _route = route;
    _observer = observer;
    observer.subscribe(this, route);
  }

  @override
  void didPopNext() => widget.onReturn();

  @override
  void dispose() {
    _observer?.unsubscribe(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
