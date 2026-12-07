import 'package:flutter/material.dart';

final livePollingRouteObserver = RouteObserver<ModalRoute<dynamic>>();

/// Stops screen-owned polling when covered by another route or backgrounded.
mixin VisibleScreenPolling<T extends StatefulWidget> on State<T>
    implements RouteAware {
  AppLifecycleListener? _pollingLifecycle;
  ModalRoute<dynamic>? _pollingRoute;
  bool _pollingVisible = false;
  int _visibilityGeneration = 0;

  bool get isPollingVisible => _pollingVisible;

  void onPollingVisibilityChanged(bool visible);

  @override
  void initState() {
    super.initState();
    _pollingLifecycle = AppLifecycleListener(
      onStateChange: (_) => _updatePollingVisibility(),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (_pollingRoute != route) {
      livePollingRouteObserver.unsubscribe(this);
      _pollingRoute = route;
      if (route != null) livePollingRouteObserver.subscribe(this, route);
    }
    _updatePollingVisibility();
  }

  void _updatePollingVisibility() {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    final visible =
        mounted &&
        (_pollingRoute?.isCurrent ?? true) &&
        (lifecycle == null || lifecycle == AppLifecycleState.resumed);
    if (visible == _pollingVisible) return;
    _pollingVisible = visible;
    final generation = ++_visibilityGeneration;
    if (!visible) {
      onPollingVisibilityChanged(false);
    } else {
      // Starting a poll can update widget/provider state; wait until build ends.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _pollingVisible && generation == _visibilityGeneration) {
          onPollingVisibilityChanged(true);
        }
      });
    }
  }

  @override
  void didPush() => _updatePollingVisibility();
  @override
  void didPop() => _updatePollingVisibility();
  @override
  void didPushNext() => _updatePollingVisibility();
  @override
  void didPopNext() => _updatePollingVisibility();

  @override
  void dispose() {
    livePollingRouteObserver.unsubscribe(this);
    _pollingLifecycle?.dispose();
    _visibilityGeneration++;
    if (_pollingVisible) {
      _pollingVisible = false;
      onPollingVisibilityChanged(false);
    }
    super.dispose();
  }
}
