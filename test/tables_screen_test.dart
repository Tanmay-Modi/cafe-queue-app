import 'package:cafe_queue_app/models/cafe_table.dart';
import 'package:cafe_queue_app/models/queue_action_result.dart';
import 'package:cafe_queue_app/models/queue_entry.dart';
import 'package:cafe_queue_app/models/cafe_settings.dart';
import 'package:cafe_queue_app/models/table_next_action.dart';
import 'package:cafe_queue_app/providers/auth_provider.dart';
import 'package:cafe_queue_app/providers/providers.dart';
import 'package:cafe_queue_app/providers/queue_provider.dart';
import 'package:cafe_queue_app/services/storage_service.dart';
import 'package:cafe_queue_app/screens/tables/tables_screen.dart';
import 'package:cafe_queue_app/screens/tables/widgets/pick_tables_sheet.dart';
import 'package:cafe_queue_app/screens/tables/widgets/give_table_sheet.dart';
import 'package:cafe_queue_app/screens/tables/widgets/table_actions_card.dart';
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

/// API double holding the cafe's tables like the server, and answering 422 for a used name.
class _TablesApi implements ApiService {
  _TablesApi(this.tables);

  List<CafeTable> tables;
  TableNextAction nextAction = const TableNextAction(action: 'none');
  List<QueueEntry> queue = const [];
  bool tableMode = true;
  final calls = <String>[];

  @override
  Future<TableNextAction> getTableNextAction(int tableId) async => nextAction;

  /// How often the queue was read, to see that a table change refreshes it.
  int queueLoads = 0;

  @override
  Future<List<QueueEntry>> getTodayQueue() async {
    queueLoads++;
    return queue;
  }

  /// When true, loading the settings fails (server not reachable).
  bool settingsFail = false;

  @override
  Future<CafeSettings> getSettings() async => settingsFail ? throw DioException(requestOptions: RequestOptions(path: '/settings')) : CafeSettings(
        averageMinutesPerParty: 10, smsEnabled: true, notificationChannel: 'whatsapp', queueEnabled: true, tableModeEnabled: tableMode,
      );

  @override
  Future<({CafeTable table, QueueActionResult call})> giveTableToGuest(int tableId, int queueEntryId) async {
    calls.add('give $tableId $queueEntryId');
    final table = _replace(tableId, (t) => CafeTable(id: t.id, name: t.name, seats: t.seats, status: 'held', heldForEntryId: queueEntryId, heldForQueueNumber: 9));
    return (table: table, call: QueueActionResult(entry: _calledGuest(queueEntryId)));
  }

  @override
  Future<CafeTable> keepTableForGuest(int tableId, int queueEntryId) async {
    calls.add('keep $tableId $queueEntryId');
    return _replace(tableId, (t) => CafeTable(
          id: t.id, name: t.name, seats: t.seats, status: 'free',
          keptForEntryId: queueEntryId, keptForQueueNumber: 2, keptForPartySize: 6, keptSeatsReady: 4,
        ));
  }

  @override
  Future<QueueActionResult> callCustomer(int id, {List<int> tableIds = const []}) async {
    calls.add('call $id $tableIds');
    return QueueActionResult(entry: _calledGuest(id));
  }

  /// Whether Restore gets the guest's table back (false: it was given to someone else meanwhile).
  bool tableBackOnRestore = true;

  @override
  Future<QueueActionResult> noShowCustomer(int id) async {
    calls.add('no-show $id');
    tables = [for (final t in tables) if (t.heldForEntryId == id) CafeTable(id: t.id, name: t.name, seats: t.seats, status: 'free') else t];
    return QueueActionResult(entry: _calledGuest(id), messageHoldSeconds: 10);
  }

  @override
  Future<QueueEntry> restoreCustomer(int id) async {
    calls.add('restore $id');
    return QueueEntry(
      id: id, queueNumber: 9, displayName: 'Sharma', phone: '9876500009', partySize: 4,
      status: 'called', source: 'staff', position: 0, createdAt: DateTime(2026, 12, 14),
      tableNames: tableBackOnRestore ? const ['T3'] : const [],
    );
  }

  QueueEntry _calledGuest(int id) => QueueEntry(
        id: id, queueNumber: 9, displayName: 'Sharma', phone: '9876500009', partySize: 4,
        status: 'called', source: 'staff', position: 0, createdAt: DateTime(2026, 12, 14),
      );

  @override
  Future<List<CafeTable>> getTables() async => tables;

  @override
  Future<List<CafeTable>> moveTableGuests(int tableId, List<int> tableIds) async {
    calls.add('move $tableId $tableIds');
    final from = tables.firstWhere((t) => t.id == tableId);
    final group = {from.name, ...from.joinedTables};
    tables = [
      for (final t in tables)
        if (tableIds.contains(t.id))
          CafeTable(id: t.id, name: t.name, seats: t.seats, status: from.status, partySize: from.partySize,
              heldForEntryId: from.heldForEntryId, heldForQueueNumber: from.heldForQueueNumber)
        else if (group.contains(t.name))
          CafeTable(id: t.id, name: t.name, seats: t.seats, status: 'free')
        else
          t,
    ];
    return [for (final t in tables) if (tableIds.contains(t.id)) t];
  }

  @override
  Future<CafeTable> freeTable(int id) async {
    calls.add('free $id');
    // Like the server: a group seated on joined tables is freed together.
    final joined = tables.firstWhere((t) => t.id == id).joinedTables;
    tables = [for (final t in tables) if (joined.contains(t.name)) CafeTable(id: t.id, name: t.name, seats: t.seats, status: 'free') else t];
    return _replace(id, (t) => CafeTable(id: t.id, name: t.name, seats: t.seats, status: 'free'));
  }

  @override
  Future<CafeTable> seatWalkInAtTable(int id, {int? partySize}) async {
    calls.add('seat $id $partySize');
    return _replace(id, (t) => CafeTable(id: t.id, name: t.name, seats: t.seats, status: 'occupied', partySize: partySize, occupiedMinutes: 0));
  }

  @override
  Future<CafeTable> createTable({required String name, required int seats}) async {
    if (tables.any((t) => t.name.toLowerCase() == name.toLowerCase())) {
      final request = RequestOptions(path: '/tables');
      throw DioException(
        requestOptions: request,
        response: Response(requestOptions: request, statusCode: 422, data: {
          'errors': {'name': 'Another table already has this name.'},
        }),
      );
    }
    calls.add('create $name $seats');
    final table = CafeTable(id: tables.length + 1, name: name, seats: seats, status: 'free');
    tables = [...tables, table];
    return table;
  }

  CafeTable _replace(int id, CafeTable Function(CafeTable) change) {
    late CafeTable changed;
    tables = [
      for (final t in tables)
        if (t.id == id) changed = change(t) else t,
    ];
    return changed;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Future<_TablesApi> _openScreen(WidgetTester tester, List<CafeTable> tables) async {
  final api = _TablesApi(tables);
  await tester.pumpWidget(ProviderScope(
    overrides: [apiServiceProvider.overrideWithValue(api)],
    child: const MaterialApp(home: TablesScreen()),
  ));
  await tester.pumpAndSettle();
  return api;
}

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('sitting time reads as minutes, then hours', () {
    expect(sittingTimeLabel(42), '42 min');
    expect(sittingTimeLabel(65), '1 h 05');
  });

  testWidgets('with no tables the owner is asked to add them', (tester) async {
    await _openScreen(tester, []);

    expect(find.text('Add your tables'), findsOneWidget);
  });

  testWidgets('each table shows its seats and status, with counts on top', (tester) async {
    await _openScreen(tester, const [
      CafeTable(id: 1, name: 'T1', seats: 2, status: 'free'),
      CafeTable(id: 2, name: 'T2', seats: 4, status: 'occupied', partySize: 3, occupiedMinutes: 52),
      CafeTable(id: 3, name: 'T3', seats: 6, status: 'blocked'),
    ]);

    expect(find.text('1 free'), findsOneWidget);
    expect(find.text('1 occupied'), findsOneWidget);
    expect(find.text('1 blocked'), findsOneWidget);
    expect(find.text('4 seats · 3 in'), findsOneWidget);
    expect(find.text('52 min'), findsOneWidget);
    expect(find.text('Blocked'), findsOneWidget);
  });

  testWidgets('freeing an occupied table is one tap in its card', (tester) async {
    final api = await _openScreen(tester, const [
      CafeTable(id: 2, name: 'T2', seats: 4, status: 'occupied', partySize: 3, occupiedMinutes: 52),
    ]);

    await tester.tap(find.text('T2'));
    await tester.pumpAndSettle();
    expect(find.text('Remove'), findsNothing, reason: 'A table with guests cannot be removed.');
    expect(find.text('Nobody is waiting in line.'), findsOneWidget);
    await tester.tap(find.text('Just Free'));
    await tester.pumpAndSettle();

    expect(api.calls, ['free 2']);
    expect(find.text('1 free'), findsOneWidget);
  });

  testWidgets('a group on joined tables shows its tables, and one tap frees all of them', (tester) async {
    final api = _TablesApi([
      for (final (id, name, others) in [(1, 'T1', ['T2', 'T3']), (2, 'T2', ['T1', 'T3']), (3, 'T3', ['T1', 'T2'])])
        CafeTable(id: id, name: name, seats: 4, status: 'occupied', partySize: 10, occupiedMinutes: 40, joinedTables: others),
      const CafeTable(id: 4, name: 'T4', seats: 4, status: 'occupied', partySize: 2, occupiedMinutes: 10),
    ]);
    await _pumpTablesWithRouter(tester, api);
    expect(find.text('4 seats · +T2 +T3'), findsOneWidget);
    expect(find.text('4 seats · 2 in'), findsOneWidget, reason: 'A table on its own looks as before.');

    await tester.tap(find.text('T1'));
    await tester.pumpAndSettle();
    expect(find.text('One group sits at T1 + T2 + T3. They leave together, so all 3 tables are freed.'), findsOneWidget);
    expect(find.text('Just Free'), findsNothing);
    await tester.tap(find.text('Free all 3 tables'));
    await tester.pumpAndSettle();

    expect(api.calls, ['free 1'], reason: 'One request; the server frees the group.');
    expect(find.text('3 free'), findsOneWidget, reason: 'The list is read again, so T2 and T3 turn free too.');
    expect(find.text('T1 + T2 + T3 are free.'), findsOneWidget);
  });

  testWidgets('a guest called to joined tables shows them on the held tile and sheet', (tester) async {
    final api = _TablesApi([
      for (final (id, name, others) in [(1, 'T1', ['T2', 'T3']), (2, 'T2', ['T1', 'T3']), (3, 'T3', ['T1', 'T2'])])
        CafeTable(id: id, name: name, seats: 4, status: 'held', partySize: 10, heldForEntryId: 9, heldForQueueNumber: 18, joinedTables: others),
    ]);
    await _pumpTablesWithRouter(tester, api);
    expect(find.text('4 seats · +T2 +T3'), findsOneWidget);
    expect(find.text('4 seats · 10 in'), findsNothing, reason: 'The group size is not shown per joined table.');

    await tester.tap(find.text('T1'));
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp(r'Held for #18 · with T2 \+ T3', caseSensitive: false)), findsOneWidget);
    expect(find.text('Waiting for #18 to arrive at T1 + T2 + T3. Seat them when they sit down.'), findsOneWidget);
  });

  test('the guest at a table is read; a walk-in or an older server means none', () {
    final base = {'id': 1, 'name': 'T1', 'seats': 4, 'status': 'occupied'};
    final seated = CafeTable.fromJson({...base, 'guest': {'queue_entry_id': 5, 'queue_number': 9, 'customer_name': 'Desai'}});
    expect(seated.guestEntryId, 5);
    expect(seated.guestLabel, '#9 Desai');
    expect(CafeTable.fromJson({...base, 'guest': {'queue_entry_id': 5, 'queue_number': 9, 'customer_name': null}}).guestLabel, '#9');
    expect(CafeTable.fromJson({...base, 'guest': null}).guestLabel, 'Walk-in');
    expect(CafeTable.fromJson({...base, 'status': 'held', 'held_for': {'queue_entry_id': 5, 'queue_number': 9}}).guestLabel, '#9',
        reason: 'An older server: the held token still names the guest.');
  });

  testWidgets('each busy table says who is there: the queue guest by token and name, or a walk-in', (tester) async {
    await _openScreen(tester, const [
      CafeTable(id: 1, name: 'T1', seats: 4, status: 'occupied', partySize: 4, occupiedMinutes: 14, guestEntryId: 5, guestQueueNumber: 9, guestName: 'Desai'),
      CafeTable(id: 2, name: 'T2', seats: 2, status: 'occupied', partySize: 2, occupiedMinutes: 3),
      CafeTable(id: 3, name: 'T3', seats: 4, status: 'held', partySize: 4, heldForEntryId: 6, heldForQueueNumber: 10, guestEntryId: 6, guestQueueNumber: 10, guestName: 'Shah'),
    ]);

    expect(find.text('#9 Desai'), findsOneWidget);
    expect(find.text('Walk-in'), findsOneWidget);
    expect(find.text('#10 Shah'), findsOneWidget);
    expect(find.text('Called'), findsOneWidget);

    await tester.tap(find.text('T1'));
    await tester.pumpAndSettle();
    expect(find.textContaining(RegExp('#9 Desai · occupied 14 min', caseSensitive: false)), findsOneWidget);
  });

  test('joined_tables from the server is read; an older server without it means none', () {
    final base = {'id': 1, 'name': 'T1', 'seats': 4, 'status': 'occupied'};
    expect(CafeTable.fromJson({...base, 'joined_tables': ['T2', 'T3']}).sittingGroupNames, 'T1 + T2 + T3');
    expect(CafeTable.fromJson(base).isJoinedSitting, isFalse);
  });

  testWidgets('seating walk-ins sends the number of guests', (tester) async {
    final api = await _openScreen(tester, const [CafeTable(id: 1, name: 'T1', seats: 4, status: 'free')]);

    await tester.tap(find.text('T1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Seat Walk-in'));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Less'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Seat 3 Guests'));
    await tester.pumpAndSettle();

    expect(api.calls, ['seat 1 3']);
    expect(find.text('1 occupied'), findsOneWidget);
  });

  testWidgets('a blank name is stopped in the app, and a used name shows the server message', (tester) async {
    final api = await _openScreen(tester, const [CafeTable(id: 1, name: 'T1', seats: 4, status: 'free')]);

    await tester.tap(find.byTooltip('Add table'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(GestureDetector, 'Add Table').last);
    await tester.pumpAndSettle();
    expect(find.text('Enter a table name.'), findsOneWidget);
    expect(api.calls, isEmpty);

    await tester.enterText(find.byType(TextFormField), 't1');
    await tester.tap(find.widgetWithText(GestureDetector, 'Add Table').last);
    await tester.pumpAndSettle();
    expect(find.text('Another table already has this name.'), findsOneWidget);
    expect(api.calls, isEmpty);
  });

  testWidgets('an occupied table offers the guest who fits and gives it in one tap', (tester) async {
    final api = _TablesApi(const [
      CafeTable(id: 2, name: 'T2', seats: 4, status: 'occupied', partySize: 3, occupiedMinutes: 52),
    ])
      ..nextAction = const TableNextAction(
        action: 'call',
        guest: TableTurnGuest(queueEntryId: 41, queueNumber: 9, customerName: 'Sharma', partySize: 4, waitedMinutes: 12),
        tables: [(id: 2, name: 'T2', seats: 4)],
        seatsReady: 4,
        seatsNeeded: 4,
        passedGuests: [(queueNumber: 2, partySize: 6, passesAfterCall: 1)],
        freeTableHints: [(queueNumber: 4, partySize: 6, tableName: 'T6')],
      );
    await _pumpTables(tester, api);

    await tester.tap(find.text('T2'));
    await tester.pumpAndSettle();
    expect(find.text('Fits'), findsOneWidget);
    expect(find.textContaining("#2 (6) doesn't fit T2. Passed 1 of 2. After 2 passes a turn is locked"), findsOneWidget);
    expect(find.text('#4 (6) fits T6, which is free. Tap T6 to call them.'), findsOneWidget);
    await tester.tap(find.text('Call #9 to T2'));
    await tester.pumpAndSettle();

    expect(api.calls, ['give 2 41']);
    expect(find.text('1 held'), findsOneWidget);
    expect(find.text('#9'), findsOneWidget);
    expect(find.text('Called'), findsOneWidget);
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets('the turn panel names only the guest who gets locked, and an occupied table is not called free', (tester) async {
    Future<void> pumpPanel(TableNextAction next, {bool tableIsFree = true}) => tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TableTurnPanel(next: next, tableName: 'T4', tableIsFree: tableIsFree, onBigButton: () {}, onGiveToOther: () {}),
            ),
          ),
        ));

    await pumpPanel(const TableNextAction(
      action: 'call',
      guest: TableTurnGuest(queueEntryId: 61, queueNumber: 61, partySize: 3),
      tables: [(id: 4, name: 'T4', seats: 4)],
      passedGuests: [(queueNumber: 58, partySize: 6, passesAfterCall: 2), (queueNumber: 60, partySize: 14, passesAfterCall: 1)],
    ));
    expect(
      find.text("#58 (6), #60 (14) don't fit T4. #58 passed 2 of 2, #60 passed 1 of 2. #58 is now locked: the next free tables are saved for them until they fit."),
      findsOneWidget,
    );

    const keep = TableNextAction(
      action: 'keep',
      guest: TableTurnGuest(queueEntryId: 58, queueNumber: 58, partySize: 6, turnLocked: true),
      tables: [(id: 4, name: 'T4', seats: 4)],
      seatsReady: 4,
      seatsNeeded: 6,
    );
    await pumpPanel(keep, tableIsFree: false);
    expect(find.textContaining('Not now? Close this card and nothing changes.'), findsOneWidget);
    await pumpPanel(keep);
    expect(find.textContaining('Not now? Close this card and T4 stays free.'), findsOneWidget);
  });

  testWidgets('a locked turn keeps the table for the big group, and the tile shows the seats', (tester) async {
    final api = _TablesApi(const [CafeTable(id: 3, name: 'T3', seats: 4, status: 'free')])
      ..nextAction = const TableNextAction(
        action: 'keep',
        guest: TableTurnGuest(queueEntryId: 51, queueNumber: 2, customerName: 'Desai', partySize: 6, passedCount: 2, turnLocked: true),
        tables: [(id: 3, name: 'T3', seats: 4)],
        seatsReady: 4,
        seatsNeeded: 6,
      );
    await _pumpTables(tester, api);

    await tester.tap(find.text('T3'));
    await tester.pumpAndSettle();
    expect(find.text('Turn locked'), findsOneWidget);
    expect(find.text('4/6 seats'), findsOneWidget);
    expect(find.textContaining("#2's turn is locked: smaller groups went ahead of them 2 times"), findsOneWidget);
    expect(find.textContaining('Not now? Close this card and T3 stays free.'), findsOneWidget);
    await tester.tap(find.text('Keep T3 for #2 · 4/6'));
    await tester.pumpAndSettle();

    expect(api.calls, ['keep 3 51']);
    expect(find.text('Kept #2 · 4/6'), findsOneWidget);
  });

  testWidgets('when kept seats are enough, the big group is called to the joined tables', (tester) async {
    final api = _TablesApi(const [
      CafeTable(id: 1, name: 'T1', seats: 2, status: 'free'),
      CafeTable(id: 3, name: 'T3', seats: 4, status: 'free', keptForEntryId: 51, keptForQueueNumber: 2, keptForPartySize: 6, keptSeatsReady: 4),
    ])
      ..nextAction = const TableNextAction(
        action: 'call_joined',
        guest: TableTurnGuest(queueEntryId: 51, queueNumber: 2, customerName: 'Desai', partySize: 6, passedCount: 2, turnLocked: true),
        tables: [(id: 3, name: 'T3', seats: 4), (id: 1, name: 'T1', seats: 2)],
        seatsReady: 6,
        seatsNeeded: 6,
      );
    await _pumpTables(tester, api);

    await tester.tap(find.text('T1'));
    await tester.pumpAndSettle();
    expect(find.text('6/6 seats'), findsOneWidget);
    await tester.tap(find.text('Call #2 to T3 + T1'));
    await tester.pumpAndSettle();

    expect(api.calls, ['give 1 51']);
    expect(find.text('#2 Desai called to T3 + T1.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets('give to someone else lists the line; a fitting row is chosen by tapping it, a too-big one is not', (tester) async {
    final api = _TablesApi(const [CafeTable(id: 3, name: 'T3', seats: 4, status: 'free')])
      ..nextAction = const TableNextAction(
        action: 'keep',
        guest: TableTurnGuest(queueEntryId: 51, queueNumber: 2, partySize: 6, turnLocked: true),
        tables: [(id: 3, name: 'T3', seats: 4)],
        seatsReady: 4,
        seatsNeeded: 6,
      )
      ..queue = [_waitingGuest(51, 2, 6, turnLocked: true), _waitingGuest(61, 6, 2)];
    await _pumpTables(tester, api);

    await tester.tap(find.text('T3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Give to someone else'));
    await tester.pumpAndSettle();
    expect(find.text('Too big'), findsOneWidget);
    await tester.tap(find.descendant(of: find.byType(GiveTableSheet), matching: find.text('#2')));
    await tester.pumpAndSettle();
    expect(api.calls, isEmpty, reason: 'The group of 6 does not fit T3.');
    await tester.tap(find.descendant(of: find.byType(GiveTableSheet), matching: find.text('#6')));
    await tester.pumpAndSettle();
    expect(find.text('Give T3 to #6'), findsOneWidget);
    await tester.tap(find.text('Call to T3'));
    await tester.pumpAndSettle();

    expect(api.calls, ['call 61 [3]']);
    expect(find.text('#6 called to T3.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets('give to someone else offers a big group when free tables joined seat them', (tester) async {
    final api = _TablesApi(const [
      CafeTable(id: 1, name: 'T1', seats: 4, status: 'free'),
      CafeTable(id: 2, name: 'T2', seats: 4, status: 'free'),
      CafeTable(id: 3, name: 'T3', seats: 4, status: 'free'),
    ])
      ..nextAction = const TableNextAction(
        action: 'call',
        guest: TableTurnGuest(queueEntryId: 61, queueNumber: 6, partySize: 2),
        tables: [(id: 1, name: 'T1', seats: 4)],
        seatsReady: 4,
        seatsNeeded: 2,
      )
      ..queue = [_waitingGuest(51, 1, 10), _waitingGuest(52, 2, 14), _waitingGuest(61, 6, 2)];
    await _pumpTables(tester, api);

    await tester.tap(find.text('T1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Give to someone else'));
    await tester.pumpAndSettle();
    expect(find.text('10 guests · joins free tables'), findsOneWidget);
    expect(find.text('Too big'), findsOneWidget, reason: '14 is more than the 12 free seats.');
    await tester.tap(find.descendant(of: find.byType(GiveTableSheet), matching: find.text('#1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Call to T1 + T2 + T3'));
    await tester.pumpAndSettle();

    expect(api.calls, ['call 51 [1, 2, 3]']);
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets('give to someone else lets the owner tick tables; a kept table is warned and an occupied one is freed first', (tester) async {
    final api = _TablesApi(const [
      CafeTable(id: 2, name: 'T2', seats: 4, status: 'occupied', partySize: 4, occupiedMinutes: 40),
      CafeTable(id: 5, name: 'T5', seats: 5, status: 'free'),
      CafeTable(id: 6, name: 'T6', seats: 6, status: 'free'),
      CafeTable(id: 7, name: 'T7', seats: 2, status: 'free', keptForEntryId: 36, keptForQueueNumber: 36, keptForPartySize: 14, keptSeatsReady: 2),
    ])
      ..nextAction = const TableNextAction(
        action: 'keep',
        guest: TableTurnGuest(queueEntryId: 36, queueNumber: 36, partySize: 14, turnLocked: true),
        tables: [(id: 7, name: 'T7', seats: 2), (id: 2, name: 'T2', seats: 4)],
        seatsReady: 6,
        seatsNeeded: 14,
      )
      ..queue = [_waitingGuest(36, 36, 14, turnLocked: true), _waitingGuest(43, 43, 8)];
    await _pumpTables(tester, api);

    await tester.tap(find.text('T2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Give to someone else'));
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byType(GiveTableSheet), matching: find.text('#43')));
    await tester.pumpAndSettle();

    // 8 guests: T2 (4) plus the fewest free tables is T5; the kept T7 is never suggested.
    expect(find.text('Give T2 to #43'), findsOneWidget);
    expect(find.text('Kept #36'), findsOneWidget);
    expect(find.text('Call to T2 + T5'), findsOneWidget);
    Finder inSheet(String text) => find.descendant(of: find.byType(PickTablesSheet), matching: find.text(text));
    await tester.tap(inSheet('T2'));
    await tester.pumpAndSettle();
    expect(find.text('Call to T2 + T5'), findsOneWidget, reason: 'The tapped table cannot be unticked.');

    // The owner's own choice: T6 next to T2, plus the kept T7, with a warning.
    await tester.tap(inSheet('T5'));
    await tester.tap(inSheet('T6'));
    await tester.tap(inSheet('T7'));
    await tester.pumpAndSettle();
    expect(find.text('T7 is kept for #36. Calling #43 takes it from them.'), findsOneWidget);
    await tester.tap(find.text('Call to T2 + T6 + T7'));
    await tester.pumpAndSettle();

    expect(api.calls, ['free 2', 'call 43 [2, 6, 7]']);
    expect(find.text('#43 called to T2 + T6 + T7.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 30));
  });

  test('the suggested tables are the fewest that seat the group, never kept for someone else', () {
    const fixed = CafeTable(id: 1, name: 'T1', seats: 4, status: 'free');
    const free = [
      CafeTable(id: 2, name: 'T2', seats: 2, status: 'free'),
      CafeTable(id: 3, name: 'T3', seats: 6, status: 'free', keptForEntryId: 99, keptForQueueNumber: 9),
      CafeTable(id: 4, name: 'T4', seats: 4, status: 'free'),
      CafeTable(id: 5, name: 'T5', seats: 2, status: 'free', keptForEntryId: 7, keptForQueueNumber: 7),
    ];
    List<String> names(int party, int entryId) => [for (final t in suggestTablesToJoin(fixed, party, entryId, free)) t.name];

    expect(names(4, 7), isEmpty, reason: 'T1 alone fits.');
    expect(names(6, 1), ['T2'], reason: 'One table, fewest spare seats.');
    expect(names(8, 1), ['T4']);
    expect(names(10, 1), ['T2', 'T4'], reason: 'T3 is kept for #9.');
    expect(names(6, 7), ['T2'], reason: 'T2 and T5 tie; the first one wins.');
    expect(names(10, 99), ['T3']);
  });

  testWidgets('Change table moves a called guest to another free table, with no message', (tester) async {
    final api = await _openScreen(tester, const [
      CafeTable(id: 3, name: 'T3', seats: 4, status: 'held', partySize: 4, heldForEntryId: 40, heldForQueueNumber: 40),
      CafeTable(id: 5, name: 'T5', seats: 4, status: 'free'),
      CafeTable(id: 8, name: 'T8', seats: 2, status: 'free', keptForEntryId: 36, keptForQueueNumber: 36, keptForPartySize: 14, keptSeatsReady: 2),
    ]);
    Finder inSheet(String text) => find.descendant(of: find.byType(MoveTablesSheet), matching: find.text(text));

    await tester.tap(find.text('T3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Change table'));
    await tester.pumpAndSettle();

    expect(find.text('Move #40'), findsOneWidget);
    expect(find.text('Kept #36 · 2/14'), findsOneWidget, reason: 'The tile says kept, not held.');
    expect(inSheet('Now'), findsOneWidget);
    // The kept table sits under its own heading, apart from the free ones.
    expect(tester.getTopLeft(inSheet('NOW AT')).dy, lessThan(tester.getTopLeft(inSheet('FREE TABLES')).dy));
    expect(tester.getTopLeft(inSheet('T5')).dy, lessThan(tester.getTopLeft(inSheet('KEPT FOR A BIG GROUP')).dy));
    expect(tester.getTopLeft(inSheet('T8')).dy, greaterThan(tester.getTopLeft(inSheet('KEPT FOR A BIG GROUP')).dy));
    expect(inSheet('Kept #36'), findsOneWidget);
    final moveButton = find.widgetWithText(QeButton, 'Move to T3');
    expect(tester.widget<QeButton>(moveButton).onPressed, isNull, reason: 'Nothing changed yet.');

    await tester.tap(inSheet('T8'));
    await tester.pumpAndSettle();
    expect(find.text('T8 is kept for #36. Moving here takes it from them.'), findsOneWidget);
    await tester.tap(inSheet('T8'));
    await tester.tap(inSheet('T3'));
    await tester.tap(inSheet('T5'));
    await tester.pumpAndSettle();
    final queueLoadsBefore = api.queueLoads;
    await tester.tap(find.text('Move to T5'));
    await tester.pumpAndSettle();

    expect(api.calls, ['move 3 [5]']);
    expect(api.queueLoads, greaterThan(queueLoadsBefore), reason: 'The queue cards name the new table.');
    expect(find.text('#40 moved to T5.'), findsOneWidget);
    expect(find.text('#40'), findsOneWidget);
  });

  testWidgets('Change table shows on occupied and joined tables, not on free or blocked ones', (tester) async {
    final api = await _openScreen(tester, const [
      CafeTable(id: 1, name: 'T1', seats: 4, status: 'occupied', partySize: 8, occupiedMinutes: 20, joinedTables: ['T2']),
      CafeTable(id: 2, name: 'T2', seats: 4, status: 'occupied', partySize: 8, occupiedMinutes: 20, joinedTables: ['T1']),
      CafeTable(id: 5, name: 'T5', seats: 6, status: 'free'),
      CafeTable(id: 6, name: 'T6', seats: 6, status: 'free'),
      CafeTable(id: 9, name: 'T9', seats: 4, status: 'blocked'),
    ]);
    Finder inSheet(String text) => find.descendant(of: find.byType(MoveTablesSheet), matching: find.text(text));

    for (final name in ['T5', 'T9']) {
      await tester.tap(find.text(name));
      await tester.pumpAndSettle();
      expect(find.text('Change table'), findsNothing, reason: '$name has nobody to move.');
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('T1'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Change table'));
    await tester.pumpAndSettle();
    expect(inSheet('Now'), findsNWidgets(2), reason: 'The whole group moves.');
    await tester.tap(inSheet('T2'));
    await tester.pumpAndSettle();
    expect(find.text('8 guests for 4 seats. Add chairs or pick another table.'), findsOneWidget);
    await tester.tap(inSheet('T1'));
    await tester.tap(inSheet('T5'));
    await tester.tap(inSheet('T6'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Move to T5 + T6'));
    await tester.pumpAndSettle();

    expect(api.calls, ['move 1 [5, 6]']);
    expect(find.text('Guests at T1 + T2 moved to T5 + T6.'), findsOneWidget);
  });

  testWidgets('the line under the tables marks the locked turn and passes', (tester) async {
    final api = _TablesApi(const [CafeTable(id: 1, name: 'T1', seats: 4, status: 'occupied', occupiedMinutes: 5)])
      ..queue = [_waitingGuest(51, 2, 6, turnLocked: true, passedCount: 2), _waitingGuest(61, 6, 2, passedCount: 1)];
    await _pumpTables(tester, api);

    expect(find.text('LINE (2)'), findsOneWidget);
    expect(find.text('Turn locked · tables are kept for them'), findsOneWidget);
    expect(find.text('Passed 1 of 2'), findsOneWidget);
  });

  testWidgets('a held table offers to seat or release its guest, and cannot be removed', (tester) async {
    await _openScreen(tester, const [
      CafeTable(id: 3, name: 'T3', seats: 4, status: 'held', partySize: 4, heldForEntryId: 41, heldForQueueNumber: 9),
    ]);

    await tester.tap(find.text('T3'));
    await tester.pumpAndSettle();

    expect(find.text('Seat #9'), findsOneWidget);
    expect(find.text('No-show #9'), findsOneWidget);
    expect(find.text('Remove'), findsNothing);
  });

  testWidgets('No-show from a held table shows the undo bar; Undo restores the guest', (tester) async {
    final api = _TablesApi(const [
      CafeTable(id: 3, name: 'T3', seats: 4, status: 'held', partySize: 4, heldForEntryId: 41, heldForQueueNumber: 9),
    ]);
    await _pumpTablesWithRouter(tester, api);

    await tester.tap(find.text('T3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No-show #9'));
    await tester.pumpAndSettle();
    expect(find.text('#9 marked as no-show. T3 is free.'), findsOneWidget);
    expect(find.text('Undo'), findsOneWidget);

    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(api.calls, ['no-show 41', 'restore 41']);
    expect(find.text('Undone. Guest is back, no message sent.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets('Undo warns when the restored guest has no table any more', (tester) async {
    final api = _TablesApi(const [
      CafeTable(id: 3, name: 'T3', seats: 4, status: 'held', partySize: 4, heldForEntryId: 41, heldForQueueNumber: 9),
    ])..tableBackOnRestore = false;
    await _pumpTablesWithRouter(tester, api);

    await tester.tap(find.text('T3'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('No-show #9'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();

    expect(find.text('#9 is back, but their table is in use now. Undo Call for #9, then give them a free table.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets('when every table is busy, Call shows a popup and calls nobody', (tester) async {
    final api = _TablesApi(const [
      CafeTable(id: 1, name: 'T1', seats: 4, status: 'occupied', occupiedMinutes: 20),
      CafeTable(id: 2, name: 'T2', seats: 4, status: 'held', heldForEntryId: 7, heldForQueueNumber: 3),
    ]);
    final results = <List<int>?>[];
    final guest = QueueEntry(
      id: 41, queueNumber: 9, displayName: 'Sharma', phone: '9876500009', partySize: 4,
      status: 'waiting', source: 'staff', position: 1, createdAt: DateTime(2026, 12, 14),
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [apiServiceProvider.overrideWithValue(api)],
      child: MaterialApp(
        home: Consumer(
          builder: (context, ref, _) => Scaffold(
            body: TextButton(
              onPressed: () async => results.add(await pickTablesForCall(context, ref, guest)),
              child: const Text('Call'),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Call'));
    await tester.pumpAndSettle();
    expect(find.text('All tables are busy'), findsOneWidget);
    expect(find.text('Please free a table first, then call the next guest.'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();

    expect(results, [null], reason: 'Nothing may be called.');
    expect(api.calls, isEmpty);
  });

  testWidgets('a cafe without tables calls as before, with no popup', (tester) async {
    final results = <List<int>?>[];
    final guest = QueueEntry(
      id: 41, queueNumber: 9, displayName: 'Sharma', phone: '9876500009', partySize: 4,
      status: 'waiting', source: 'staff', position: 1, createdAt: DateTime(2026, 12, 14),
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [apiServiceProvider.overrideWithValue(_TablesApi(const []))],
      child: MaterialApp(
        home: Consumer(
          builder: (context, ref, _) => Scaffold(
            body: TextButton(
              onPressed: () async => results.add(await pickTablesForCall(context, ref, guest)),
              child: const Text('Call'),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Call'));
    await tester.pumpAndSettle();

    expect(find.text('All tables are busy'), findsNothing);
    expect(results, [<int>[]]);
  });

  testWidgets('with Table management off, Call is the plain call even when tables are busy', (tester) async {
    final api = _TablesApi(const [CafeTable(id: 1, name: 'T1', seats: 4, status: 'occupied', occupiedMinutes: 20)])..tableMode = false;
    final results = <List<int>?>[];
    final guest = _waitingGuest(41, 9, 4);
    await tester.pumpWidget(ProviderScope(
      overrides: [apiServiceProvider.overrideWithValue(api)],
      child: MaterialApp(
        home: Consumer(
          builder: (context, ref, _) => Scaffold(
            body: TextButton(
              onPressed: () async => results.add(await pickTablesForCall(context, ref, guest)),
              child: const Text('Call'),
            ),
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Call'));
    await tester.pumpAndSettle();

    expect(find.text('All tables are busy'), findsNothing);
    expect(results, [<int>[]]);
  });

  testWidgets('the Tables tab shows only when Table management is on', (tester) async {
    for (final on in [false, true]) {
      final api = _TablesApi(const [])..tableMode = on;
      await tester.pumpWidget(ProviderScope(
        key: ValueKey(on),
        overrides: [apiServiceProvider.overrideWithValue(api)],
        child: const MaterialApp(home: Scaffold(bottomNavigationBar: BottomNav(currentIndex: 1))),
      ));
      await tester.pumpAndSettle();

      expect(find.text('Tables'), on ? findsOneWidget : findsNothing);
      expect(find.text('Queue'), findsOneWidget);
    }
  });

  testWidgets('the Tables tab stays when the server cannot be reached, from the last loaded setting', (tester) async {
    await _pumpBottomNav(tester, _TablesApi(const [])..tableMode = true, key: const ValueKey('online'));
    expect(find.text('Tables'), findsOneWidget);

    // App opened again with no connection: the saved setting keeps the tab.
    await _pumpBottomNav(tester, _TablesApi(const [])..settingsFail = true, key: const ValueKey('offline'));
    expect(find.text('Tables'), findsOneWidget);
  });

  testWidgets('with no setting ever loaded and no connection, the tab is hidden as before', (tester) async {
    await _pumpBottomNav(tester, _TablesApi(const [])..settingsFail = true);
    expect(find.text('Tables'), findsNothing);
  });

  test('switching Table management off is remembered too, and sign-out forgets the setting', () async {
    final api = _TablesApi(const [])..tableMode = true;
    final container = ProviderContainer(overrides: [apiServiceProvider.overrideWithValue(api)]);
    addTearDown(container.dispose);
    final keep = container.listen(tableModeProvider, (_, _) {});
    await container.read(settingsProvider.future);
    expect(container.read(lastKnownTableModeProvider), isTrue);
    expect(await StorageService().readTableModeEnabled(), isTrue);

    api.tableMode = false;
    container.invalidate(settingsProvider);
    await container.read(settingsProvider.future);
    expect(container.read(lastKnownTableModeProvider), isFalse);
    expect(await StorageService().readTableModeEnabled(), isFalse);

    await container.read(authProvider.notifier).logout();
    expect(container.read(lastKnownTableModeProvider), isNull);
    expect(await StorageService().readTableModeEnabled(), isNull, reason: 'Sign-out clears the phone storage.');
    keep.close();
  });
}

/// The bottom bar alone, with this API.
Future<void> _pumpBottomNav(WidgetTester tester, _TablesApi api, {Key? key}) async {
  await tester.pumpWidget(ProviderScope(
    key: key,
    overrides: [apiServiceProvider.overrideWithValue(api)],
    child: const MaterialApp(home: Scaffold(bottomNavigationBar: BottomNav(currentIndex: 1))),
  ));
  await tester.pumpAndSettle();
}

/// Like the app: a router, so the small toasts after an Undo are drawn and can be found.
Future<void> _pumpTablesWithRouter(WidgetTester tester, _TablesApi api) async {
  final router = GoRouter(routes: [GoRoute(path: '/', builder: (_, _) => const TablesScreen())]);
  AppSnackBar.attachRouter(router);
  await tester.pumpWidget(ProviderScope(
    overrides: [apiServiceProvider.overrideWithValue(api)],
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pumpAndSettle();
}

Future<void> _pumpTables(WidgetTester tester, _TablesApi api) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [apiServiceProvider.overrideWithValue(api)],
    child: const MaterialApp(home: TablesScreen()),
  ));
  await tester.pumpAndSettle();
}

QueueEntry _waitingGuest(int id, int token, int size, {bool turnLocked = false, int passedCount = 0}) => QueueEntry(
      id: id, queueNumber: token, displayName: 'Guest', phone: '98765000$token', partySize: size,
      status: 'waiting', source: 'staff', position: 1, createdAt: DateTime(2026, 12, 15),
      turnLocked: turnLocked, passedCount: passedCount,
    );
