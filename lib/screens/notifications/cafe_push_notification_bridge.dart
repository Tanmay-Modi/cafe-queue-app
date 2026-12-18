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
import '../../providers/tables_provider.dart';
import '../../services/cafe_push_notification_service.dart';
import 'widgets/in_app_notification_banner.dart';
import 'widgets/table_alert_cleaner.dart';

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

/// The push data kind of "T2 is free" (see the server's CafePushMessageService).
const _tableFreedKind = 'table_freed';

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
      if (_getsPushes) {
        unawaited(ref.read(cafePushNotificationProvider).registerDevice());
      }
      final initial = await messaging.getInitialMessage();
      if (mounted && initial != null) _handleTap(initial);
    } catch (_) {
      // The regular inbox remains available without Firebase.
    }
  }

  /// Admin news goes to the owner's phones only.
  bool get _signedIn {
    final auth = ref.read(authProvider).valueOrNull;
    return auth?.status == AuthStatus.authenticated && auth!.account.isOwner;
  }

  /// Phones that register for pushes: the owner's, and staff who call guests ("T2 is free").
  bool get _getsPushes {
    final auth = ref.read(authProvider).valueOrNull;
    return auth?.status == AuthStatus.authenticated && auth!.account.getsPushAlerts;
  }

  void _showUpdate(RemoteMessage message) {
    if (message.data['kind'] == _tableFreedKind) {
      _refreshReadyTables();
      return;
    }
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

  /// "T2 is free" while the app is open: the Ready tables panel refreshes, and clicks and vibrates
  /// itself when the new table shows up, so no banner is needed.
  void _refreshReadyTables() {
    if (!_getsPushes) return;
    unawaited(ref.read(tablesProvider.notifier).silentRefresh());
    unawaited(ref.read(queueProvider.notifier).silentRefresh());
  }

  void _handleTap(RemoteMessage message) {
    if (message.data['kind'] == _tableFreedKind) {
      if (ref.read(authProvider).isLoading) {
        _pendingTap = message;
      } else if (_getsPushes) {
        ref.read(routerProvider).go('/queue');
        _refreshReadyTables();
      }
      return;
    }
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
      if (!_ready || account?.status != AuthStatus.authenticated || !account!.account.getsPushAlerts) return;
      if (previous?.valueOrNull?.cafeId != account.cafeId) {
        unawaited(ref.read(cafePushNotificationProvider).registerDevice());
      }
      final pending = _pendingTap;
      _pendingTap = null;
      if (pending != null) _handleTap(pending);
    });
    return TableAlertCleaner(child: widget.child);
  }

  @override
  void dispose() {
    unawaited(_foreground?.cancel());
    unawaited(_opened?.cancel());
    super.dispose();
  }
}
