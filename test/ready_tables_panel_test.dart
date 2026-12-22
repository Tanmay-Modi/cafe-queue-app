import 'package:cafe_queue_app/models/cafe_table.dart';
import 'package:cafe_queue_app/models/queue_entry.dart';
import 'package:cafe_queue_app/models/table_next_action.dart';
import 'package:cafe_queue_app/providers/providers.dart';
import 'package:cafe_queue_app/screens/queue/widgets/ready_tables_panel.dart';
import 'package:cafe_queue_app/services/api_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

/// API double: free tables, waiting guests, and the server's "whose turn" answer per table.
class _PanelApi implements ApiService {
  _PanelApi({required this.tables, required this.queue, required this.nextActions});

  final List<CafeTable> tables;
  final List<QueueEntry> queue;
  final Map<int, TableNextAction> nextActions;
  final askedTableIds = <int>[];

  @override
  Future<List<CafeTable>> getTables() async => tables;

  @override
  Future<List<QueueEntry>> getTodayQueue() async => queue;

  @override
  Future<TableNextAction> getTableNextAction(int tableId) async {
    askedTableIds.add(tableId);
    return nextActions[tableId] ?? const TableNextAction(action: 'none');
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

List<CafeTable> _freeTables(int count) => [
      for (var i = 1; i <= count; i++) CafeTable(id: i, name: 'T$i', seats: 4, status: 'free'),
    ];

QueueEntry _guest(int id, {int partySize = 2}) => QueueEntry(
      id: id, queueNumber: id, displayName: 'Guest $id', phone: '98765000$id', partySize: partySize,
      status: 'waiting', source: 'staff', position: id, createdAt: DateTime(2026, 12, 21),
    );

TableNextAction _callAt(CafeTable table, QueueEntry guest) => TableNextAction(
      action: 'call',
      guest: TableTurnGuest(queueEntryId: guest.id, queueNumber: guest.queueNumber, customerName: guest.displayName, partySize: guest.partySize),
      tables: [(id: table.id, name: table.name, seats: table.seats)],
    );

Future<_PanelApi> _pumpPanel(WidgetTester tester, _PanelApi api) async {
  await tester.pumpWidget(ProviderScope(
    overrides: [apiServiceProvider.overrideWithValue(api)],
    child: const MaterialApp(home: Scaffold(body: SingleChildScrollView(child: ReadyTablesPanel()))),
  ));
  await tester.pumpAndSettle();
  return api;
}

void main() {
  testWidgets('one waiting guest and 11 free tables: one row, the rest in one line, one request', (tester) async {
    final tables = _freeTables(11);
    final guest = _guest(5);
    final api = await _pumpPanel(tester, _PanelApi(tables: tables, queue: [guest], nextActions: {1: _callAt(tables[0], guest)}));

    expect(find.text('1 guest can be seated · 11 tables free'), findsOneWidget);
    expect(find.text('Call #5 to T1'), findsOneWidget);
    expect(find.textContaining('Nobody else in line fits'), findsNothing);
    expect(find.text('Also free: T2, T3, T4, T5 +6 more'), findsOneWidget);
    expect(api.askedTableIds, [1]);
  });

  testWidgets('five guests show three rows until Show more', (tester) async {
    final tables = _freeTables(6);
    final guests = [for (var id = 1; id <= 5; id++) _guest(id)];
    await _pumpPanel(tester, _PanelApi(
      tables: tables,
      queue: guests,
      nextActions: {for (var i = 0; i < 5; i++) tables[i].id: _callAt(tables[i], guests[i])},
    ));

    expect(find.text('5 guests can be seated · 6 tables free'), findsOneWidget);
    expect(find.textContaining('Call #'), findsNWidgets(3));
    expect(find.text('Also free: T6'), findsOneWidget);

    await tester.tap(find.text('Show 2 more'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Call #'), findsNWidgets(5));
    expect(find.text('Show 2 more'), findsNothing);
  });

  testWidgets('a big group waiting for seats keeps its Keep row', (tester) async {
    final tables = _freeTables(3);
    final group = _guest(2, partySize: 6);
    await _pumpPanel(tester, _PanelApi(tables: tables, queue: [group], nextActions: {
      1: TableNextAction(
        action: 'keep',
        guest: TableTurnGuest(queueEntryId: 2, queueNumber: 2, partySize: 6, turnLocked: true),
        tables: [(id: 1, name: 'T1', seats: 4)],
        seatsReady: 4,
        seatsNeeded: 6,
      ),
    }));

    expect(find.text('Keep for #2'), findsOneWidget);
    expect(find.text('Also free: T2, T3'), findsOneWidget);
  });

  testWidgets('when nobody fits any table, one row keeps Other guest reachable', (tester) async {
    final api = await _pumpPanel(tester, _PanelApi(tables: _freeTables(3), queue: [_guest(7, partySize: 9)], nextActions: const {}));

    expect(find.text('3 tables free'), findsOneWidget);
    expect(find.text('Nobody else in line fits T1 alone.'), findsOneWidget);
    expect(find.text('Other guest'), findsOneWidget);
    expect(find.text('Also free: T2, T3'), findsOneWidget);
    expect(api.askedTableIds, [1, 2, 3]);
  });

  testWidgets('with nobody waiting the panel stays hidden', (tester) async {
    final api = await _pumpPanel(tester, _PanelApi(tables: _freeTables(4), queue: const [], nextActions: const {}));

    expect(find.byType(Container), findsNothing);
    expect(api.askedTableIds, isEmpty);
  });
}
