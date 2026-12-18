import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/queue_provider.dart';

/// Tells screens when another page covers them or comes off them (registered on the app router).
final RouteObserver<ModalRoute<void>> appRouteObserver = UncoverOnRemoveRouteObserver();

/// A route observer that also uncovers a screen when the page on top is removed rather than popped:
/// `context.go` from a pushed page (Add customer -> View Queue) removes it, and a plain [RouteObserver]
/// would leave the screen below paused for good.
class UncoverOnRemoveRouteObserver extends RouteObserver<ModalRoute<void>> {
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) {
    super.didRemove(route, previousRoute);
    if (route is ModalRoute<void> && previousRoute is ModalRoute<void>) didPop(route, previousRoute);
  }
}

/// Keeps a screen's data live while, and only while, the screen is actually visible.
///
/// - Re-reads on open, then every [liveRefreshInterval].
/// - Pauses while another page is open on top (guest details, Add customer, notifications...) and
///   while the app is in the background, and catches up the moment the screen is visible again.
/// - [scheduleRetry] retries a failed load every few seconds without restarting on each rebuild.
mixin LiveRefresh<T extends ConsumerStatefulWidget> on ConsumerState<T>, WidgetsBindingObserver, RouteAware {
  static const Duration _retryDelay = Duration(seconds: 3);

  Timer? _liveTimer;
  Timer? _retryTimer;
  ModalRoute<void>? _route;
  bool _covered = false;
  bool _inBackground = false;

  /// Re-reads the screen's data in the background (no loading state).
  void liveRefresh();

  bool get _visible => mounted && !_covered && !_inBackground;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Data is kept between screens, so fetch fresh data as soon as the screen opens.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_visible) liveRefresh();
    });
    _startTimer();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final route = ModalRoute.of(context);
    if (route != null && route != _route) {
      if (_route != null) appRouteObserver.unsubscribe(this);
      _route = route;
      appRouteObserver.subscribe(this, route);
    }
  }

  @override
  void dispose() {
    appRouteObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    _liveTimer?.cancel();
    _retryTimer?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _inBackground = false;
      _catchUp();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _inBackground = true;
      _liveTimer?.cancel();
    }
  }

  /// Another page was opened on top of this screen.
  @override
  void didPushNext() {
    _covered = true;
    _liveTimer?.cancel();
  }

  /// The page on top was closed, so this screen is visible again.
  @override
  void didPopNext() {
    _covered = false;
    _catchUp();
  }

  void _catchUp() {
    if (!_visible) return;
    liveRefresh();
    _startTimer();
  }

  void _startTimer() {
    _liveTimer?.cancel();
    _liveTimer = Timer.periodic(liveRefreshInterval, (_) {
      if (_visible) liveRefresh();
    });
  }

  /// Retries a failed load after a short wait. Safe to call from build: a pending retry is kept, not restarted.
  void scheduleRetry(VoidCallback retry) {
    if (_retryTimer?.isActive ?? false) return;
    _retryTimer = Timer(_retryDelay, () {
      if (_visible) {
        retry();
      } else if (mounted) {
        scheduleRetry(retry);
      }
    });
  }

  void cancelRetry() => _retryTimer?.cancel();
}
