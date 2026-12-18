import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/cafe_table.dart';
import '../models/queue_action_result.dart';
import 'providers.dart';
import 'queue_provider.dart';

/// The cafe's tables. Each action shows the server's answer for that table at once, then re-reads
/// the list in the background, so a change made on another phone shows up too.
class TablesNotifier extends AsyncNotifier<List<CafeTable>> with BackgroundLoad<List<CafeTable>> {
  @override
  Future<List<CafeTable>> build() {
    ref.watch(apiServiceProvider);
    return fetch();
  }

  @override
  Future<List<CafeTable>> fetch() => ref.read(apiServiceProvider).getTables();

  @override
  bool sameData(List<CafeTable> a, List<CafeTable> b) => listEquals(a, b);

  Future<void> _afterChange(CafeTable changed) {
    final current = state.valueOrNull;
    if (current != null) {
      final known = current.any((t) => t.id == changed.id);
      applyData(known ? [for (final t in current) t.id == changed.id ? changed : t] : [...current, changed]);
    }
    return reload();
  }

  Future<CafeTable> createTable({required String name, required int seats}) async {
    final table = await ref.read(apiServiceProvider).createTable(name: name, seats: seats);
    await _afterChange(table);
    return table;
  }

  Future<CafeTable> updateTable(int id, {required String name, required int seats}) async {
    final table = await ref.read(apiServiceProvider).updateTable(id, name: name, seats: seats);
    await _afterChange(table);
    return table;
  }

  Future<void> deleteTable(int id) async {
    await ref.read(apiServiceProvider).deleteTable(id);
    final current = state.valueOrNull;
    if (current != null) applyData([for (final t in current) if (t.id != id) t]);
    await reload();
  }

  Future<CafeTable> seatWalkIn(int id, {int? partySize}) async =>
      _apply(await ref.read(apiServiceProvider).seatWalkInAtTable(id, partySize: partySize));

  Future<CafeTable> freeTable(int id) async => _apply(await ref.read(apiServiceProvider).freeTable(id));

  Future<CafeTable> blockTable(int id) async => _apply(await ref.read(apiServiceProvider).blockTable(id));

  Future<CafeTable> unblockTable(int id) async => _apply(await ref.read(apiServiceProvider).unblockTable(id));

  /// Frees the table and calls the guest to it in one step; the queue list is refreshed too.
  Future<QueueActionResult> freeAndCall(int tableId, int queueEntryId) async {
    final answer = await ref.read(apiServiceProvider).freeTableAndCall(tableId, queueEntryId);
    await _afterChange(answer.table);
    ref.read(queueProvider.notifier).silentRefresh();
    return answer.call;
  }

  /// Gives the table to the guest (freeing it first if guests sat there); the queue list is refreshed too.
  Future<QueueActionResult> giveToGuest(int tableId, int queueEntryId) async {
    final answer = await ref.read(apiServiceProvider).giveTableToGuest(tableId, queueEntryId);
    await _afterChange(answer.table);
    ref.read(queueProvider.notifier).silentRefresh();
    return answer.call;
  }

  /// Moves the guests of the table to [tableIds] ("Change table"), then re-reads the list (the left
  /// tables are free) and the queue, whose cards name the guest's tables.
  Future<List<CafeTable>> moveGuests(int tableId, List<int> tableIds) async {
    final moved = await ref.read(apiServiceProvider).moveTableGuests(tableId, tableIds);
    await reload();
    ref.read(queueProvider.notifier).silentRefresh();
    return moved;
  }

  /// Keeps the table for a waiting big group (freeing it first if guests sat there).
  Future<CafeTable> keepForGuest(int tableId, int queueEntryId) async =>
      _apply(await ref.read(apiServiceProvider).keepTableForGuest(tableId, queueEntryId));

  Future<CafeTable> _apply(CafeTable table) async {
    await _afterChange(table);
    return table;
  }
}

final tablesProvider = AsyncNotifierProvider<TablesNotifier, List<CafeTable>>(TablesNotifier.new);
