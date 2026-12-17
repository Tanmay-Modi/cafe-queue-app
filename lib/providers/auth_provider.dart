import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/app_account.dart';
import 'account_status_provider.dart';
import 'cafe_push_notification_provider.dart';
import '../services/api_service.dart';
import 'providers.dart';
import 'queue_provider.dart';

enum AuthStatus { unknown, authenticated, unauthenticated }

class AuthState {
  final AuthStatus status;
  final String? cafeName;
  final int? cafeId;
  /// Who is signed in: the owner or a staff member and their jobs.
  final AppAccount account;

  const AuthState({
    required this.status,
    this.cafeName,
    this.cafeId,
    this.account = AppAccount.owner,
  });

  const AuthState.unknown()         : status = AuthStatus.unknown,       cafeName = null, cafeId = null, account = AppAccount.owner;
  const AuthState.unauthenticated() : status = AuthStatus.unauthenticated, cafeName = null, cafeId = null, account = AppAccount.owner;
}

class AuthNotifier extends AsyncNotifier<AuthState> {
  bool _loggingOut = false;

  bool get isLoggingOut => _loggingOut;

  @override
  Future<AuthState> build() => _checkAuth();

  Future<AuthState> _checkAuth() async {
    final storage = ref.read(storageServiceProvider);
    // Read together: each secure-storage read is a separate platform call.
    final (token, cafeName, cafeId, account) =
        await (storage.getToken(), storage.getCafeName(), storage.getCafeId(), storage.readAccount()).wait;
    if (token == null) return const AuthState.unauthenticated();
    return AuthState(status: AuthStatus.authenticated, cafeName: cafeName, cafeId: cafeId, account: account);
  }

  /// Signs in with the code sent to [phone]. The session lasts until sign-out.
  Future<void> loginWithOtp({required String phone, required String otp}) async {
    // No loading state: the router reacts to auth state; the screen shows its own spinner.
    final data = await ref.read(apiServiceProvider).loginWithOtp(phone: phone, otp: otp);
    await _startSession(data);
    // On failure, DioException propagates to the caller — state stays unauthenticated.
  }

  /// Creates the café with the registration code sent to [phone] and signs the owner in.
  Future<void> register({
    required String cafeName,
    required String managerName,
    required String phone,
    required String otp,
  }) async {
    final data = await ref.read(apiServiceProvider).register(
      cafeName:    cafeName,
      managerName: managerName,
      phone:       phone,
      otp:         otp,
    );
    await _startSession(data);
  }

  /// Saves the token from a sign-in or registration answer and publishes the signed-in state.
  Future<void> _startSession(Map<String, dynamic> data) async {
    final suspended = data['account_status'] == 'suspended';
    ref.read(accountSuspendedProvider.notifier).state = suspended;
    ref.read(suspensionReasonProvider.notifier).state = suspended ? ApiService.suspensionReason(data) : null;
    ref.read(supportDetailsProvider.notifier).state =
        (data['support'] as Map?)?.cast<String, dynamic>() ?? const {};
    final account = AppAccount.fromJson((data['account'] as Map?)?.cast<String, dynamic>());
    await ref.read(storageServiceProvider).saveAuth(
      token:    data['token'] as String,
      cafeId:   data['cafe_id'] as int,
      cafeName: data['cafe_name'] as String,
      account:  account,
    );
    _invalidateCafeData();
    state = AsyncValue.data(AuthState(
      status:   AuthStatus.authenticated,
      cafeName: data['cafe_name'] as String,
      cafeId:   data['cafe_id'] as int,
      account:  account,
    ));
  }

  /// Signs out on this phone. [endServerSession] (the owner tapped Sign Out) also ends
  /// the session on every other phone; it is off when the token is already invalid.
  Future<void> logout({bool cleanupPushDevice = false, bool endServerSession = false}) async {
    if (_loggingOut) return;
    _loggingOut = true;
    try {
      // Publish unauthenticated immediately. Do not wait for storage or push
      // cleanup: otherwise mounted settings/QR providers keep retrying with a
      // deleted JWT and produce an endless stream of 401 requests.
      ref.read(accountSuspendedProvider.notifier).state = false;
      ref.read(suspensionReasonProvider.notifier).state = null;
      ref.read(supportDetailsProvider.notifier).state = const {};
      ref.read(lastKnownTableModeProvider.notifier).forget();
      state = const AsyncValue.data(AuthState.unauthenticated());

      String? token;
      try {
        final storage = ref.read(storageServiceProvider);
        if (endServerSession) token = await storage.getToken();
        await storage.clearAuth();
      } catch (_) {
        // The in-memory auth state is still cleared below.
      }
      // Best-effort and not awaited: signing out here must not wait for the network.
      if (token != null) unawaited(_endServerSession(token));

      // Push cleanup is best-effort and must not hold up navigation. It is
      // disabled by default because the account may already have been deleted.
      if (cleanupPushDevice) {
        try {
          await ref.read(cafePushNotificationProvider)
              .unregisterDevice()
              .timeout(const Duration(seconds: 3));
        } catch (_) {}
      }
    } finally {
      _loggingOut = false;
    }
  }

  /// Asks the server to end the owner's sessions; a failure leaves this phone signed out anyway.
  Future<void> _endServerSession(String token) async {
    try {
      await ref.read(apiServiceProvider).logoutOwner(token);
    } catch (_) {}
  }

  /// Prevents Riverpod from showing the previous cafe when another owner logs in.
  void _invalidateCafeData() {
    ref.invalidate(profileProvider);
    ref.invalidate(settingsProvider);
    ref.invalidate(queueProvider);
    ref.invalidate(dashboardProvider);
    ref.invalidate(qrCodeProvider);
    ref.invalidate(historyProvider);
  }
}

final authProvider = AsyncNotifierProvider<AuthNotifier, AuthState>(AuthNotifier.new);

/// Who is signed in; the owner while nobody is (screens behind sign-in never see that case).
final appAccountProvider = Provider<AppAccount>((ref) => ref.watch(authProvider.select((auth) => auth.valueOrNull?.account ?? AppAccount.owner)));
