import 'package:cafe_queue_app/models/app_account.dart';
import 'package:cafe_queue_app/models/cafe_settings.dart';
import 'package:cafe_queue_app/models/cafe_table.dart';
import 'package:cafe_queue_app/models/queue_entry.dart';
import 'package:cafe_queue_app/models/staff_member.dart';
import 'package:cafe_queue_app/models/table_next_action.dart';
import 'package:cafe_queue_app/providers/auth_provider.dart';
import 'package:cafe_queue_app/providers/providers.dart';
import 'package:cafe_queue_app/screens/staff/staff_screen.dart';
import 'package:cafe_queue_app/screens/tables/tables_screen.dart';
import 'package:cafe_queue_app/screens/widgets/qe_ui.dart';
import 'package:cafe_queue_app/screens/widgets/shared.dart';
import 'package:cafe_queue_app/services/api_service.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_fonts/google_fonts.dart';

/// API double: the cafe's tables, whose turn it is, and the staff list.
class _StaffApi implements ApiService {
  List<CafeTable> tables = const [
    CafeTable(id: 1, name: 'T1', seats: 4, status: 'free'),
    CafeTable(id: 2, name: 'T2', seats: 4, status: 'occupied', partySize: 2, occupiedMinutes: 30),
    CafeTable(id: 3, name: 'T3', seats: 4, status: 'held', partySize: 2, heldForEntryId: 9, heldForQueueNumber: 9),
  ];
  List<StaffMember> staff = [];
  final calls = <String>[];
  int nextActionLoads = 0;

  @override
  Future<List<CafeTable>> getTables() async => tables;

  @override
  Future<List<QueueEntry>> getTodayQueue() async => const [];

  @override
  Future<CafeSettings> getSettings() async => CafeSettings(
        averageMinutesPerParty: 10, smsEnabled: true, notificationChannel: 'whatsapp', queueEnabled: true, tableModeEnabled: true,
      );

  @override
  Future<TableNextAction> getTableNextAction(int tableId) async {
    nextActionLoads++;
    return const TableNextAction(action: 'none');
  }

  @override
  Future<List<StaffMember>> getStaff() async => staff;

  @override
  Future<StaffMember> addStaffMember({required String name, required String phone, required bool canManageQueue, required bool canManageTables}) async {
    calls.add('add $name $phone queue=$canManageQueue tables=$canManageTables');
    if (phone == '9000000000') {
      throw DioException(
        requestOptions: RequestOptions(path: '/staff'),
        response: Response(requestOptions: RequestOptions(path: '/staff'), statusCode: 422, data: {'errors': {'phone': 'This number already has a QueueEasy account.'}}),
      );
    }
    final member = StaffMember(id: staff.length + 1, name: name, phone: phone, canManageQueue: canManageQueue, canManageTables: canManageTables);
    staff = [...staff, member];
    return member;
  }

  @override
  Future<void> removeStaffMember(int id) async {
    calls.add('remove $id');
    staff = [for (final m in staff) if (m.id != id) m];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const _queueManager = AppAccount(isOwner: false, name: 'Meena', canManageQueue: true, canManageTables: false);
const _tableManager = AppAccount(isOwner: false, name: 'Ravi', canManageQueue: false, canManageTables: true);

/// The Tables page as [account] sees it.
Future<void> _pumpTables(WidgetTester tester, _StaffApi api, AppAccount account) async {
  final router = GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const TablesScreen())]);
  AppSnackBar.attachRouter(router);
  await tester.pumpWidget(ProviderScope(
    overrides: [apiServiceProvider.overrideWithValue(api), appAccountProvider.overrideWithValue(account)],
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pumpAndSettle();
}

/// The labels of the bottom bar for [account].
Future<List<String>> _tabLabels(WidgetTester tester, AppAccount account) async {
  await tester.pumpWidget(ProviderScope(
    key: UniqueKey(),
    overrides: [apiServiceProvider.overrideWithValue(_StaffApi()), appAccountProvider.overrideWithValue(account)],
    child: const MaterialApp(home: Scaffold(bottomNavigationBar: BottomNav(currentIndex: 2))),
  ));
  await tester.pumpAndSettle();
  return [
    for (final label in ['Dashboard', 'Queue', 'Tables', 'QR Code', 'Profile'])
      if (find.text(label).evaluate().isNotEmpty) label,
  ];
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('Account', () {
    test('reads the owner and staff from the sign-in answer, and old sessions are the owner', () {
      expect(AppAccount.fromJson(null), AppAccount.owner);
      expect(AppAccount.fromJson({'type': 'owner', 'name': 'Raj', 'can_manage_queue': true, 'can_manage_tables': true}).isOwner, isTrue);
      final staff = AppAccount.fromJson({'type': 'staff', 'name': 'Ravi', 'can_manage_queue': false, 'can_manage_tables': true});
      expect(staff, _tableManager);
      expect(AppAccount.fromJson(staff.toJson()), staff, reason: 'Saved and read back the same.');
    });

    test('each job opens only its own pages and starts on its own home', () {
      expect(AppAccount.owner.homeRoute, '/dashboard');
      expect(_queueManager.homeRoute, '/queue');
      expect(_tableManager.homeRoute, '/tables');

      for (final path in ['/queue', '/queue/add', '/queue/history', '/queue/7', '/tables', '/qr-code', '/profile', '/notifications']) {
        expect(_queueManager.allowsPage(path), isTrue, reason: path);
      }
      for (final path in ['/dashboard', '/settings', '/staff']) {
        expect(_queueManager.allowsPage(path), isFalse, reason: path);
        expect(AppAccount.owner.allowsPage(path), isTrue, reason: path);
      }
      for (final path in ['/tables', '/profile', '/queue/7']) {
        expect(_tableManager.allowsPage(path), isTrue, reason: path);
      }
      for (final path in ['/queue', '/queue/add', '/qr-code', '/notifications', '/dashboard', '/settings', '/staff']) {
        expect(_tableManager.allowsPage(path), isFalse, reason: path);
      }
    });
  });

  testWidgets('the bottom bar shows only the tabs of the job', (tester) async {
    expect(await _tabLabels(tester, AppAccount.owner), ['Dashboard', 'Queue', 'Tables', 'QR Code', 'Profile']);
    expect(await _tabLabels(tester, _queueManager), ['Queue', 'Tables', 'QR Code', 'Profile']);
    expect(await _tabLabels(tester, _tableManager), ['Tables', 'Profile']);
  });

  testWidgets('a table manager frees and moves tables, but never calls guests or changes the setup', (tester) async {
    final api = _StaffApi();
    await _pumpTables(tester, api, _tableManager);
    expect(find.byTooltip('Add table'), findsNothing);
    expect(find.text('Add table'), findsNothing);
    expect(find.text('Open queue'), findsNothing);

    await tester.tap(find.text('T2'));
    await tester.pumpAndSettle();
    expect(find.text('Just Free'), findsOneWidget);
    expect(find.text('Change table'), findsOneWidget);
    expect(find.text('Edit'), findsNothing);
    expect(api.nextActionLoads, 0, reason: 'Whose turn it is belongs to the queue manager.');
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.text('T1'));
    await tester.pumpAndSettle();
    expect(find.text('T1 is free. The queue manager calls the next guest.'), findsOneWidget);
    expect(find.text('Seat Walk-in'), findsNothing);
    expect(find.text('Block Table'), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.text('T3'));
    await tester.pumpAndSettle();
    expect(find.text('Seat #9'), findsOneWidget, reason: 'Both jobs may seat a guest who arrived.');
    expect(find.text('No-show #9'), findsNothing);
  });

  testWidgets('a queue manager calls and seats walk-ins, but never frees or moves tables', (tester) async {
    final api = _StaffApi();
    await _pumpTables(tester, api, _queueManager);
    expect(find.text('Open queue'), findsOneWidget);

    await tester.tap(find.text('T2'));
    await tester.pumpAndSettle();
    expect(find.text('Just Free'), findsNothing);
    expect(find.text('Change table'), findsNothing);
    expect(find.text('Only the owner can change this table.'), findsOneWidget);
    expect(api.nextActionLoads, 0, reason: 'Calling to a busy table would free it, which is the table manager\'s job.');
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.text('T1'));
    await tester.pumpAndSettle();
    expect(find.text('Seat Walk-in'), findsOneWidget);
    expect(find.text('Block Table'), findsNothing);
    expect(api.nextActionLoads, 1, reason: 'A free table shows whose turn it is.');
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.text('T3'));
    await tester.pumpAndSettle();
    expect(find.text('No-show #9'), findsOneWidget);
    expect(find.text('Change table'), findsNothing);
  });

  testWidgets('the owner adds staff with a job, sees a taken number, and removes them', (tester) async {
    final api = _StaffApi();
    final router = GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const StaffScreen())]);
    AppSnackBar.attachRouter(router);
    await tester.pumpWidget(ProviderScope(
      overrides: [apiServiceProvider.overrideWithValue(api)],
      child: MaterialApp.router(routerConfig: router),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Add your staff'), findsOneWidget);

    await tester.tap(find.text('Add Staff'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'Ravi');
    await tester.enterText(find.byType(TextFormField).at(1), '9000000000');
    await tester.tap(find.text('Queue manager'));
    await tester.tap(find.text('Table manager'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(QeButton, 'Add Staff').last);
    await tester.pumpAndSettle();
    expect(find.text('This number already has a QueueEasy account.'), findsOneWidget);

    await tester.enterText(find.byType(TextFormField).at(1), '9123456780');
    await tester.tap(find.widgetWithText(QeButton, 'Add Staff').last);
    await tester.pumpAndSettle();
    expect(api.calls.last, 'add Ravi 9123456780 queue=false tables=true', reason: 'Queue was unticked, Tables ticked.');
    expect(find.text('Ravi'), findsOneWidget);
    expect(find.text('Table manager'), findsOneWidget);

    await tester.tap(find.text('Ravi'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.widgetWithText(QeButton, 'Remove'));
    await tester.tap(find.widgetWithText(QeButton, 'Remove'));
    await tester.pumpAndSettle();
    expect(find.text('Remove Ravi?'), findsOneWidget);
    await tester.tap(find.text('Remove').last);
    await tester.pumpAndSettle();
    expect(api.calls.last, 'remove 1');
    expect(find.text('Add your staff'), findsOneWidget);
  });
}
