import 'dart:async';

import 'package:cafe_queue_app/models/cafe_profile.dart';
import 'package:cafe_queue_app/models/cafe_settings.dart';
import 'package:cafe_queue_app/models/dashboard_stats.dart';
import 'package:cafe_queue_app/models/queue_action_result.dart';
import 'package:cafe_queue_app/models/queue_entry.dart';
import 'package:cafe_queue_app/providers/auth_provider.dart';
import 'package:cafe_queue_app/providers/owner_notifications_provider.dart';
import 'package:cafe_queue_app/providers/providers.dart';
import 'package:cafe_queue_app/screens/dashboard/dashboard_screen.dart';
import 'package:cafe_queue_app/screens/profile/profile_screen.dart';
import 'package:cafe_queue_app/screens/qr_code/qr_code_screen.dart';
import 'package:cafe_queue_app/screens/queue/queue_detail_screen.dart';
import 'package:cafe_queue_app/screens/queue/queue_history_screen.dart';
import 'package:cafe_queue_app/screens/queue/today_queue_screen.dart';
import 'package:cafe_queue_app/screens/settings/settings_screen.dart';
import 'package:cafe_queue_app/screens/widgets/shared.dart';
import 'package:cafe_queue_app/screens/widgets/skeleton/skeleton_kit.dart';
import 'package:cafe_queue_app/services/api_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

/// Every load stays pending until the test completes it, so screens stay in their loading state.
class _PendingApi implements ApiService {
  final entry = Completer<QueueEntry>();
  final callResult = Completer<QueueActionResult>();
  final settings = Completer<CafeSettings>();

  @override
  Future<DashboardStats> getDashboard() => Completer<DashboardStats>().future;
  @override
  Future<List<QueueEntry>> getTodayQueue() => Completer<List<QueueEntry>>().future;
  @override
  Future<List<QueueEntry>> getQueueHistory({required String date}) => Completer<List<QueueEntry>>().future;
  @override
  Future<CafeProfile> getProfile() => Completer<CafeProfile>().future;
  @override
  Future<CafeSettings> getSettings() => settings.future;
  @override
  Future<Map<String, dynamic>> getQrCode() => Completer<Map<String, dynamic>>().future;
  @override
  Future<QueueEntry> getEntry(int id) => entry.future;
  @override
  Future<QueueActionResult> callCustomer(int id, {List<int> tableIds = const []}) => callResult.future;
  @override
  Future<int> countUnreadOwnerNotifications() async => 0;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _SignedInAuth extends AuthNotifier {
  @override
  Future<AuthState> build() async => AuthState(status: AuthStatus.authenticated, cafeName: 'Brew & Co');
}

QueueEntry _waitingEntry() => QueueEntry.fromJson({
  'id': 7,
  'queue_number': 14,
  'customer_name': 'Asha',
  'phone': '9876543210',
  'party_size': 4,
  'status': 'waiting',
  'created_at': '2026-11-27T09:00:00Z',
});

Future<_PendingApi> _pumpScreen(WidgetTester tester, Widget screen, {bool reduceMotion = false}) async {
  final api = _PendingApi();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        apiServiceProvider.overrideWithValue(api),
        authProvider.overrideWith(_SignedInAuth.new),
        ownerUnreadCountProvider.overrideWith((ref) async => 0),
      ],
      child: MediaQuery(
        data: MediaQueryData(disableAnimations: reduceMotion, size: const Size(390, 844)),
        child: MaterialApp(home: screen),
      ),
    ),
  );
  await tester.pump();
  return api;
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  final screens = <String, (Widget, String)>{
    'dashboard': (const DashboardScreen(), 'Loading dashboard'),
    'today queue': (const TodayQueueScreen(), 'Loading queue'),
    'history': (const QueueHistoryScreen(), 'Loading history'),
    'queue detail': (const QueueDetailScreen(entryId: 7), 'Loading customer'),
    'profile': (const ProfileScreen(), 'Loading profile'),
    'settings': (const SettingsScreen(), 'Loading settings'),
    'qr code': (const QrCodeScreen(), 'Loading QR code'),
  };

  for (final MapEntry(key: name, value: (screen, label)) in screens.entries) {
    testWidgets('$name shows its skeleton, not the full-screen loader', (tester) async {
      await _pumpScreen(tester, screen);

      expect(find.byType(SkeletonPulse), findsOneWidget);
      expect(find.bySemanticsLabel(label), findsOneWidget);
      expect(find.byType(BrandedLoadingPanel), findsNothing);
    });
  }

  testWidgets('dashboard keeps the real hero while the stats load', (tester) async {
    await _pumpScreen(tester, const DashboardScreen());

    expect(find.text('Brew & Co'), findsWidgets);
    expect(find.byType(SkeletonPulse), findsOneWidget);
  });

  testWidgets('skeleton pulses normally and stays still with reduced motion', (tester) async {
    await _pumpScreen(tester, const SettingsScreen());
    final moving = tester.widget<FadeTransition>(
      find.descendant(of: find.byType(SkeletonPulse), matching: find.byType(FadeTransition)).first,
    );
    final before = moving.opacity.value;
    await tester.pump(const Duration(milliseconds: 450));
    expect(moving.opacity.value, isNot(before));

    await _pumpScreen(tester, const ProfileScreen(), reduceMotion: true);
    final still = tester.widget<FadeTransition>(
      find.descendant(of: find.byType(SkeletonPulse), matching: find.byType(FadeTransition)).first,
    );
    final stillBefore = still.opacity.value;
    await tester.pump(const Duration(milliseconds: 450));
    expect(still.opacity.value, stillBefore);
    expect(stillBefore, 1.0);
  });

  testWidgets('queue detail keeps the entry visible while an action runs', (tester) async {
    final api = await _pumpScreen(tester, const QueueDetailScreen(entryId: 7));
    api.entry.complete(_waitingEntry());
    await tester.pump();
    await tester.pump();
    expect(find.text('#14'), findsOneWidget);
    // Call reads the Table management switch first; off means the plain call.
    api.settings.complete(CafeSettings(averageMinutesPerParty: 10, smsEnabled: true, notificationChannel: 'whatsapp', queueEnabled: true));

    await tester.tap(find.text('Call Customer'));
    await tester.pump();
    await tester.pump();

    expect(find.text('#14'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    expect(find.byType(SkeletonPulse), findsNothing);
    expect(find.byType(BrandedLoadingPanel), findsNothing);
  });
}
