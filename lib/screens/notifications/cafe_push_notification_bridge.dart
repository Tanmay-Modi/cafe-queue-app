import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/router.dart';
import '../../providers/account_status_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/cafe_push_notification_provider.dart';
import '../../providers/owner_notifications_provider.dart';
import '../../providers/queue_provider.dart';
import '../../services/cafe_push_notification_service.dart';
import 'widgets/in_app_notification_banner.dart';

class CafePushNotificationBridge extends ConsumerStatefulWidget {
  const CafePushNotificationBridge({
    required this.messengerKey,
    required this.child,
    super.key,
  });

  final GlobalKey<ScaffoldMessengerState> messengerKey;
  final Widget child;

  @override
  ConsumerState<CafePushNotificationBridge> createState() =>
      _CafePushNotificationBridgeState();
}

class _CafePushNotificationBridgeState
    extends ConsumerState<CafePushNotificationBridge> {
  StreamSubscription<RemoteMessage>? _foreground;
  StreamSubscription<RemoteMessage>? _opened;
  bool _ready = false;
  RemoteMessage? _pendingTap;

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    try {
      final messaging = await CafePushNotificationService.initialize();
      if (!mounted || messaging == null) return;
      ref.read(cafePushNotificationProvider).attach(messaging);
      _ready = true;
      _foreground = FirebaseMessaging.onMessage.listen(_showUpdate);
      _opened = FirebaseMessaging.onMessageOpenedApp.listen(_handleTap);
      if (_signedIn) {
        unawaited(ref.read(cafePushNotificationProvider).registerDevice());
      }
      final initial = await messaging.getInitialMessage();
      if (mounted && initial != null) _handleTap(initial);
    } catch (_) {
      // The regular inbox remains available without Firebase.
    }
  }

  /// Push alerts go to the owner's phones only; staff phones are not registered with the server.
  bool get _signedIn {
    final auth = ref.read(authProvider).valueOrNull;
    return auth?.status == AuthStatus.authenticated && auth!.account.isOwner;
  }

  void _showUpdate(RemoteMessage message) {
    if (!_signedIn || message.data['kind'] != 'cafe_update') return;
    ref.invalidate(ownerUnreadCountProvider);
    ref.invalidate(ownerNotificationsProvider);
    final overlay = ref
        .read(routerProvider)
        .routerDelegate
        .navigatorKey
        .currentState
        ?.overlay;
    if (overlay != null) {
      InAppNotificationBanner.show(
        overlay: overlay,
        title: message.notification?.title ?? 'QueueEasy',
        body: message.notification?.body,
        onOpen: () => _handleTap(message),
      );
    }
    unawaited(_refreshAccount());
  }

  /// Re-reads the dashboard: the API interceptor picks up suspension or an expired login, and the
  /// Dashboard tab shows the fresh numbers. Errors are ignored there (the interceptor handles them).
  Future<void> _refreshAccount() async {
    await ref.read(dashboardProvider.notifier).silentRefresh();
  }

  void _handleTap(RemoteMessage message) {
    if (message.data['kind'] != 'cafe_update') return;
    if (ref.read(authProvider).isLoading) {
      _pendingTap = message;
      return;
    }
    if (_signedIn) unawaited(_openUpdate());
  }

  Future<void> _openUpdate() async {
    await _refreshAccount();
    if (!mounted || !_signedIn || ref.read(accountSuspendedProvider)) return;
    ref.invalidate(ownerUnreadCountProvider);
    ref.invalidate(ownerNotificationsProvider);
    final router = ref.read(routerProvider);
    if (router.routeInformationProvider.value.uri.path != '/notifications') {
      unawaited(router.push<void>('/notifications'));
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(authProvider, (previous, next) {
      final account = next.valueOrNull;
      if (!_ready || account?.status != AuthStatus.authenticated || !account!.account.isOwner) return;
      if (previous?.valueOrNull?.cafeId != account.cafeId) {
        unawaited(ref.read(cafePushNotificationProvider).registerDevice());
      }
      final pending = _pendingTap;
      _pendingTap = null;
      if (pending != null) _handleTap(pending);
    });
    return widget.child;
  }

  @override
  void dispose() {
    unawaited(_foreground?.cancel());
    unawaited(_opened?.cancel());
    super.dispose();
  }
}
