import 'package:cafe_queue_app/models/app_account.dart';
import 'package:cafe_queue_app/models/cafe_profile.dart';
import 'package:cafe_queue_app/models/cafe_settings.dart';
import 'package:cafe_queue_app/models/cafe_table.dart';
import 'package:cafe_queue_app/models/queue_action_result.dart';
import 'package:cafe_queue_app/models/queue_entry.dart';
import 'package:cafe_queue_app/models/staff_member.dart';
import 'package:cafe_queue_app/models/table_next_action.dart';
import 'package:cafe_queue_app/providers/auth_provider.dart';
import 'package:cafe_queue_app/providers/providers.dart';
import 'package:cafe_queue_app/providers/queue_provider.dart';
import 'package:cafe_queue_app/screens/profile/profile_screen.dart';
import 'package:cafe_queue_app/screens/queue/today_queue_screen.dart';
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
  List<QueueEntry> queue = const [];
  TableNextAction nextAction = const TableNextAction(action: 'none');
  final calls = <String>[];
  int nextActionLoads = 0;

  @override
  Future<List<CafeTable>> getTables() async => tables;

  @override
  Future<List<QueueEntry>> getTodayQueue() async => queue;

  @override
  Future<CafeSettings> getSettings() async => CafeSettings(
        averageMinutesPerParty: 10, smsEnabled: true, notificationChannel: 'whatsapp', queueEnabled: true, tableModeEnabled: true,
      );

  @override
  Future<TableNextAction> getTableNextAction(int tableId) async {
    nextActionLoads++;
    return tables.firstWhere((t) => t.id == tableId).isFree ? nextAction : const TableNextAction(action: 'none');
  }

  @override
  Future<CafeTable> keepTableForGuest(int tableId, int queueEntryId) async {
    calls.add('keep table $tableId for guest $queueEntryId');
    final kept = tables.firstWhere((t) => t.id == tableId);
    return CafeTable(id: kept.id, name: kept.name, seats: kept.seats, status: 'free', keptForEntryId: queueEntryId);
  }

  @override
  Future<({CafeTable table, QueueActionResult call})> giveTableToGuest(int tableId, int queueEntryId) async {
    calls.add('give table $tableId to guest $queueEntryId');
    final call = await callCustomer(queueEntryId, tableIds: [tableId]);
    calls.removeLast();
    return (table: tables.firstWhere((t) => t.id == tableId), call: call);
  }

  @override
  Future<QueueActionResult> callCustomer(int id, {List<int> tableIds = const []}) async {
    calls.add('call $id to $tableIds');
    final names = [for (final t in tables) if (tableIds.contains(t.id)) t.name];
    tables = [for (final t in tables) tableIds.contains(t.id) ? CafeTable(id: t.id, name: t.name, seats: t.seats, status: 'held') : t];
    final guest = queue.firstWhere((e) => e.id == id);
    final called = QueueEntry.fromJson({..._guestJsonFor(guest), 'status': 'called', 'table_names': names});
    queue = [for (final e in queue) e.id == id ? called : e];
    return QueueActionResult(entry: called);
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

/// Guest #14 Asha, 2 guests, waiting.
const _guestJson = <String, dynamic>{
  'id': 7, 'queue_number': 14, 'customer_name': 'Asha', 'phone': '9876543210', 'party_size': 2, 'status': 'waiting',
  'created_at': '2026-12-18T09:00:00Z',
};

/// Guest #15 Ravi Shah, 2 guests, waiting after Asha.
final _secondGuestJson = <String, dynamic>{..._guestJson, 'id': 8, 'queue_number': 15, 'customer_name': 'Ravi Shah', 'phone': '9876543211'};

Map<String, dynamic> _guestJsonFor(QueueEntry e) => e.id == 7 ? _guestJson : _secondGuestJson;

/// The server suggests Asha for every free table (it does not know about the other rows).
final _ashaForEveryTable = TableNextAction.fromJson({
  'action': 'call',
  'guest': {'queue_entry_id': 7, 'queue_number': 14, 'customer_name': 'Asha', 'party_size': 2},
});

/// The Queue tab with T1 free while Asha's turn is locked: the server says keep T1 for her (4 of 9 seats).
Future<_StaffApi> _pumpQueueWithKeepTable(WidgetTester tester, {required bool alreadyKept}) async {
  final api = _StaffApi()
    ..tables = [CafeTable(id: 1, name: 'T1', seats: 4, status: 'free', keptForEntryId: alreadyKept ? 7 : null)]
    ..queue = [QueueEntry.fromJson(_guestJson)]
    ..nextAction = TableNextAction.fromJson({
      'action': 'keep',
      'guest': {'queue_entry_id': 7, 'queue_number': 14, 'customer_name': 'Asha', 'party_size': 2},
      'seats_ready': 4,
      'seats_needed': 9,
    });
  final router = GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const TodayQueueScreen())]);
  AppSnackBar.attachRouter(router);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      apiServiceProvider.overrideWithValue(api),
      appAccountProvider.overrideWithValue(_queueManager),
      tableModeProvider.overrideWithValue(true),
    ],
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pumpAndSettle();
  return api;
}

/// The Queue tab for a queue manager with two free tables (T1 and T5) and Asha and Ravi waiting.
Future<_StaffApi> _pumpQueueWithTwoFreeTables(WidgetTester tester) async {
  final api = _StaffApi()
    ..tables = const [
      CafeTable(id: 1, name: 'T1', seats: 4, status: 'free'),
      CafeTable(id: 2, name: 'T2', seats: 4, status: 'occupied', partySize: 2, occupiedMinutes: 30),
      CafeTable(id: 5, name: 'T5', seats: 2, status: 'free'),
    ]
    ..queue = [QueueEntry.fromJson(_guestJson), QueueEntry.fromJson(_secondGuestJson)]
    ..nextAction = _ashaForEveryTable;
  final router = GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const TodayQueueScreen())]);
  AppSnackBar.attachRouter(router);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      apiServiceProvider.overrideWithValue(api),
      appAccountProvider.overrideWithValue(_queueManager),
      tableModeProvider.overrideWithValue(true),
    ],
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pumpAndSettle();
  return api;
}

/// Ends the screen's live refresh timers before the test ends.
Future<void> _closeScreen(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 30));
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

  testWidgets('a table manager seats walk-ins, frees and moves tables, but never calls guests or changes the setup', (tester) async {
    final api = _StaffApi();
    await _pumpTables(tester, api, _tableManager);
    expect(find.byTooltip('Add table'), findsNothing);
    expect(find.text('Add table'), findsNothing);
    expect(find.text('Open queue'), findsNothing);

    await tester.tap(find.text('T2'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(QeButton, 'Free'), findsOneWidget);
    expect(find.text('Move'), findsOneWidget);
    expect(find.text('Edit'), findsNothing);
    expect(api.nextActionLoads, 0, reason: 'Whose turn it is belongs to the queue manager.');
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.text('T1'));
    await tester.pumpAndSettle();
    expect(find.text('T1 is free. Seat a walk-in, or the queue manager calls the next guest.'), findsOneWidget);
    expect(find.text('Seat Walk-in'), findsOneWidget);
    expect(find.text('Block Table'), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.text('T3'));
    await tester.pumpAndSettle();
    expect(find.text('Seat #9'), findsOneWidget, reason: 'Both jobs may seat a guest who arrived.');
    expect(find.text('No-show #9'), findsNothing);
  });

  testWidgets('a queue manager only looks at tables: no walk-in, free, move, call or no-show there', (tester) async {
    final api = _StaffApi();
    await _pumpTables(tester, api, _queueManager);
    expect(find.text('Open queue'), findsOneWidget);

    await tester.tap(find.text('T2'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(QeButton, 'Free'), findsNothing);
    expect(find.text('Move'), findsNothing);
    expect(find.text('The table manager frees this table when the guests leave.'), findsOneWidget);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.text('T1'));
    await tester.pumpAndSettle();
    expect(find.text('T1 is free. Call a guest to it from the Queue tab.'), findsOneWidget);
    expect(find.text('Seat Walk-in'), findsNothing);
    expect(find.text('Block Table'), findsNothing);
    await tester.tapAt(const Offset(10, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.text('T3'));
    await tester.pumpAndSettle();
    expect(find.text('Waiting for #9. Seat them or mark no-show from the Queue tab.'), findsOneWidget);
    expect(find.text('Seat #9'), findsNothing);
    expect(find.text('No-show #9'), findsNothing);
    expect(find.text('Move'), findsNothing);
    expect(api.nextActionLoads, 0, reason: 'Whose turn it is shows on the Queue tab, not on a table.');
  });

  testWidgets('two free tables show two rows, and nobody is suggested twice', (tester) async {
    final api = await _pumpQueueWithTwoFreeTables(tester);

    expect(find.text('2 tables ready'), findsOneWidget);
    expect(find.text('T1 is free · 4 seats'), findsOneWidget);
    expect(find.text('Suggested: #14 Asha, 2 guests.'), findsOneWidget);
    expect(find.text('T5 is free · 2 seats'), findsOneWidget);
    expect(find.text('Suggested: #15 Ravi Shah, 2 guests.'), findsOneWidget, reason: 'Asha is already suggested for T1.');
    expect(api.nextActionLoads, 2, reason: 'Only the free tables are asked about.');
    await _closeScreen(tester);
  });

  testWidgets('a table for a locked big group shows Keep, and once kept only says it is waiting', (tester) async {
    final api = await _pumpQueueWithKeepTable(tester, alreadyKept: false);
    expect(find.text('Keep for #14'), findsOneWidget);
    await tester.tap(find.text('Keep for #14'));
    await tester.pumpAndSettle();
    expect(api.calls, ['keep table 1 for guest 7']);
    await _closeScreen(tester);

    await _pumpQueueWithKeepTable(tester, alreadyKept: true);
    expect(find.text('Kept for #14 Asha, 2 guests (4/9 seats ready). Waiting for more tables.'), findsOneWidget);
    expect(find.text('Keep for #14'), findsNothing, reason: 'Keeping it again does nothing.');
    expect(find.text('Other guest'), findsOneWidget);
    await _closeScreen(tester);
  });

  testWidgets('the table is already chosen, so Call is one tap with Undo', (tester) async {
    final api = await _pumpQueueWithTwoFreeTables(tester);

    await tester.tap(find.text('Call #14 to T1'));
    await tester.pumpAndSettle();

    expect(api.calls, ['give table 1 to guest 7']);
    expect(find.text('#14 Asha called to T1.'), findsOneWidget);
    expect(find.text('Call #14 to T1'), findsNothing, reason: 'T1 is held now, so its row is gone.');
    await _closeScreen(tester);
  });

  testWidgets('Other guest picks someone else, who is called to that same table at once', (tester) async {
    final api = await _pumpQueueWithTwoFreeTables(tester);

    await tester.tap(find.text('Other guest').first);
    await tester.pumpAndSettle();
    expect(find.text('Who gets T1?'), findsOneWidget);
    await tester.tap(find.textContaining('Ravi Shah').last);
    await tester.pumpAndSettle();

    expect(api.calls, ['give table 1 to guest 8']);
    await _closeScreen(tester);
  });

  testWidgets('a table manager sees who a held table waits for, and since when', (tester) async {
    final calledAt = DateTime.now().subtract(const Duration(minutes: 3)).toUtc().toIso8601String();
    final api = _StaffApi()..queue = [QueueEntry.fromJson({..._guestJson, 'id': 9, 'queue_number': 9, 'status': 'called', 'called_at': calledAt})];
    await _pumpTables(tester, api, _tableManager);

    await tester.tap(find.text('T3'));
    await tester.pumpAndSettle();
    expect(find.text('Waiting for #9 · called 3 min ago. Seat them when they sit down.'), findsOneWidget);
    expect(find.text('Seat #9'), findsOneWidget);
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

  testWidgets('staff see their name, job and cafe on Profile with no Edit; the owner still can edit', (tester) async {
    for (final (account, editButtons) in [(_tableManager, 0), (AppAccount.owner, 3)]) {
      await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          apiServiceProvider.overrideWithValue(_StaffApi()),
          appAccountProvider.overrideWithValue(account),
          profileProvider.overrideWith((ref) async => const CafeProfile(id: 1, name: 'Brew & Co', slug: 'brew-co', plan: 'free')),
        ],
        child: const MaterialApp(home: ProfileScreen()),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Edit'), findsNWidgets(editButtons), reason: account.isOwner ? 'owner' : 'staff');
    }
    expect(find.text('Brew & Co'), findsWidgets);
  });
}
