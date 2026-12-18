import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../providers/account_status_provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/owner_notifications_provider.dart';
import '../../providers/providers.dart';
import '../../providers/queue_provider.dart';
import '../../providers/tables_provider.dart';
import 'account_suspended_screen.dart';

/// Covers the whole app with the suspended screen while the account is suspended.
class AccountSuspensionGuard extends ConsumerWidget {
  final Widget child;
  const AccountSuspensionGuard({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final suspended = ref.watch(accountSuspendedProvider);
    final signedIn =
        ref.watch(authProvider).valueOrNull?.status == AuthStatus.authenticated;
    final blocked = suspended && signedIn;
    final loginSupport = ref.watch(supportDetailsProvider);
    // Settings are fetched only while the block screen shows and login gave no support details,
    // so the app does not call the API on every start.
    final support = !blocked || loginSupport.isNotEmpty
        ? loginSupport
        : (ref.watch(settingsProvider).valueOrNull?.support ?? const <String, dynamic>{});

    // The app stays mounted underneath so the router keeps its state.
    return Stack(
      children: [
        ExcludeFocus(
          excluding: blocked,
          child: ExcludeSemantics(excluding: blocked, child: child),
        ),
        if (blocked)
          Positioned.fill(
            child: AccountSuspendedScreen(
              reason: ref.watch(suspensionReasonProvider),
              support: support,
              onCheckAgain: () => _checkAccountStatus(ref),
              onSignOut: () => ref.read(authProvider.notifier).logout(cleanupPushDevice: ref.read(appAccountProvider).getsPushAlerts, endServerSession: true),
            ),
          ),
      ],
    );
  }

  /// Returns a message when the account is still blocked or the server is unreachable.
  Future<String?> _checkAccountStatus(WidgetRef ref) async {
    try {
      // Staff cannot open the Dashboard, so they check with the profile, which every account may read.
      if (ref.read(appAccountProvider).isOwner) {
        await ref.read(apiServiceProvider).getDashboard();
      } else {
        await ref.read(apiServiceProvider).getProfile();
      }
      ref.invalidate(dashboardProvider);
      ref.invalidate(queueProvider);
      ref.invalidate(tablesProvider);
      ref.invalidate(profileProvider);
      ref.invalidate(ownerUnreadCountProvider);
      ref.invalidate(ownerNotificationsProvider);
      return null;
    } on DioException catch (e) {
      return e.response?.statusCode == 403
          ? 'Your account is still suspended.'
          : 'Could not reach the server. Please try again.';
    } catch (_) {
      return 'Something went wrong. Please try again.';
    }
  }
}
