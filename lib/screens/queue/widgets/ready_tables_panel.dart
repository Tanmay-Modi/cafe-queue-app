import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../config/app_theme.dart';
import '../../../models/cafe_table.dart';
import '../../../models/queue_entry.dart';
import '../../../providers/providers.dart';
import '../../../providers/queue_provider.dart';
import '../../../providers/tables_provider.dart';
import '../../tables/widgets/give_table_sheet.dart';
import '../../tables/widgets/table_actions_card.dart';
import '../../tables/widgets/table_sheets.dart';
import '../../widgets/qe_ui.dart';
import '../../widgets/shared.dart';
import '../../widgets/undo_snack_bar.dart';

/// One free table on the panel: the guest suggested for it (none when nobody else in line fits) and the
/// tables they are called to ("T2", or "T2 + T4" for a big group). [keepsForBigGroup] means the table
/// waits for a big group instead of a call; [alreadyKept] means it is kept for them already.
typedef ReadyTableRow = ({
  CafeTable table,
  QueueEntry? guest,
  String calledToNames,
  bool keepsForBigGroup,
  bool alreadyKept,
  int seatsReady,
  int seatsNeeded,
});

/// Top of the Queue tab while a table is free and guests wait: one row per free table with the guest
/// whose turn it is. The table is already chosen, so Call is one tap (with Undo); "Other guest" picks
/// someone else for the same table. A guest is suggested for one table only. New free tables click and vibrate once.
class ReadyTablesPanel extends ConsumerStatefulWidget {
  const ReadyTablesPanel({super.key});

  @override
  ConsumerState<ReadyTablesPanel> createState() => _ReadyTablesPanelState();
}

class _ReadyTablesPanelState extends ConsumerState<ReadyTablesPanel> {
  /// The free tables and waiting guests the shown rows were worked out for.
  String _lookedUpFor = '';
  List<ReadyTableRow> _rows = const [];
  Set<int> _announcedTableIds = const {};
  bool _firstLookUp = true;

  @override
  Widget build(BuildContext context) {
    final tables = ref.watch(tablesProvider).valueOrNull ?? const <CafeTable>[];
    final entries = ref.watch(queueProvider).valueOrNull ?? const <QueueEntry>[];
    final free = [
      for (final t in tables)
        if (t.isFree) t,
    ];
    final waiting = [
      for (final e in entries)
        if (e.status == 'waiting' || e.status == 'next') e,
    ];

    final lookUpKey =
        '${free.map((t) => '${t.id}:${t.keptForEntryId}').join(',')}|${waiting.map((e) => '${e.id}:${e.partySize}').join(',')}';
    if (lookUpKey != _lookedUpFor) {
      _lookedUpFor = lookUpKey;
      Future.microtask(() => _lookUpRows(free, waiting, lookUpKey));
    }
    if (_rows.isEmpty) return const SizedBox.shrink();

    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        decoration: BoxDecoration(
          color: AppTheme.greenBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: AppTheme.green.withValues(alpha: 0.35)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Icon(LucideIcons.armchair, size: 18, color: AppTheme.green),
                const SizedBox(width: 8),
                Text(
                  _rows.length == 1 ? 'Ready table' : '${_rows.length} tables ready',
                  style: AppTheme.sans(14, weight: FontWeight.w800, color: AppTheme.green),
                ),
              ],
            ),
            for (final row in _rows) _ReadyRow(row: row, onCall: () => _call(row), onOtherGuest: () => _callOtherGuest(row)),
          ],
        ),
      ),
    );
  }

  /// Asks the server whose turn each free table is, in table order. A guest already suggested for an
  /// earlier table is not suggested again: the next guest in line who fits the table alone is used.
  Future<void> _lookUpRows(List<CafeTable> free, List<QueueEntry> waiting, String lookUpKey) async {
    final rows = <ReadyTableRow>[];
    if (waiting.isNotEmpty) {
      final api = ref.read(apiServiceProvider);
      final suggestedGuestIds = <int>{};
      final tablesInARow = <int>{};
      try {
        for (final table in free) {
          if (tablesInARow.contains(table.id)) continue;
          final next = await api.getTableNextAction(table.id);
          final serverGuest = next.hasGuest ? waiting.where((e) => e.id == next.guest!.queueEntryId).firstOrNull : null;
          QueueEntry? guest;
          var tableIds = <int>{table.id};
          var calledToNames = table.name;
          if (serverGuest != null && !suggestedGuestIds.contains(serverGuest.id)) {
            guest = serverGuest;
            if (next.tables.isNotEmpty) {
              tableIds = {for (final t in next.tables) t.id};
              calledToNames = next.tableNames;
            }
          } else {
            guest = waiting.where((e) => !suggestedGuestIds.contains(e.id) && e.partySize <= table.seats).firstOrNull;
          }
          final keeps = guest != null && guest.id == serverGuest?.id && next.isKeep;
          if (guest != null) suggestedGuestIds.add(guest.id);
          if (!keeps) tablesInARow.addAll(tableIds);
          rows.add((
            table: table,
            guest: guest,
            calledToNames: calledToNames,
            keepsForBigGroup: keeps,
            alreadyKept: keeps && table.keptForEntryId == guest.id,
            seatsReady: next.seatsReady,
            seatsNeeded: next.seatsNeeded,
          ));
        }
      } catch (_) {
        rows.clear();
      }
    }
    if (!mounted || lookUpKey != _lookedUpFor) return;

    final tableIds = {for (final row in rows) row.table.id};
    if (!_firstLookUp && tableIds.difference(_announcedTableIds).isNotEmpty) {
      SystemSound.play(SystemSoundType.click);
      HapticFeedback.heavyImpact();
    }
    _firstLookUp = false;
    setState(() {
      _rows = rows;
      _announcedTableIds = tableIds;
    });
  }

  /// Call: the guest is called to this table at once (the server joins more free tables for a big
  /// group), with Undo; Keep holds the table for a big group whose turn is locked.
  Future<void> _call(ReadyTableRow row) async {
    final guest = row.guest!;
    if (row.keepsForBigGroup) {
      try {
        await ref.read(tablesProvider.notifier).keepForGuest(row.table.id, guest.id);
        if (mounted) AppSnackBar.success(context, '${row.table.name} kept for #${guest.queueNumber} ${guest.displayName}.');
      } catch (e) {
        if (mounted) showTableActionError(context, ref, e);
      }
      return;
    }
    await _giveTableWithUndo(row.table, guest.id, '#${guest.queueNumber} ${guest.displayName}');
  }

  /// Other guest: pick anyone in line; they are called to this same table at once.
  Future<void> _callOtherGuest(ReadyTableRow row) async {
    final choice = await qeShowModal<TableGuestChoice>(context, builder: (_) => GiveTableSheet(table: row.table));
    if (choice == null || !mounted) return;
    await _giveTableWithUndo(row.table, choice.queueEntryId, choice.label);
  }

  /// Calls the guest to [table] and shows the undo bar; the message waits until it closes.
  Future<void> _giveTableWithUndo(CafeTable table, int entryId, String guestLabel) async {
    final messenger = ScaffoldMessenger.of(context);
    final tables = ref.read(tablesProvider.notifier);
    final queue = ref.read(queueProvider.notifier);
    try {
      final result = await tables.giveToGuest(table.id, entryId);
      final calledTo = result.entry.tableNames.isEmpty ? table.name : result.entry.tableNames.join(' + ');
      UndoSnackBar.show(
        messenger,
        message: '$guestLabel called to $calledTo.',
        onUndo: () async {
          await queue.undoCall(entryId);
          await tables.reload();
        },
        visibleFor: result.undoWindow,
        messageHoldSeconds: result.messageHoldSeconds,
      );
    } catch (e) {
      if (mounted) showTableActionError(context, ref, e);
    }
  }
}

/// "T2 is free · 5 seats / Suggested: #9 Desai, 4 guests." with "Call #9 to T2" and Other guest.
class _ReadyRow extends StatelessWidget {
  final ReadyTableRow row;
  final VoidCallback onCall;
  final VoidCallback onOtherGuest;
  const _ReadyRow({required this.row, required this.onCall, required this.onOtherGuest});

  @override
  Widget build(BuildContext context) {
    final guest = row.guest;
    final suggestion = guest == null
        ? 'Nobody else in line fits ${row.table.name} alone.'
        : row.alreadyKept
        ? 'Kept for #${guest.queueNumber} ${guest.displayName}, ${guestCountLabel(guest.partySize)} (${row.seatsReady}/${row.seatsNeeded} seats ready). Waiting for more tables.'
        : row.keepsForBigGroup
        ? 'Keep for #${guest.queueNumber} ${guest.displayName}, ${guestCountLabel(guest.partySize)} (${row.seatsReady}/${row.seatsNeeded} seats ready).'
        : 'Suggested: #${guest.queueNumber} ${guest.displayName}, ${guestCountLabel(guest.partySize)}.';

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0x3315803D))),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${row.table.name} is free · ${seatsLabel(row.table.seats)}',
            style: AppTheme.sans(13.5, weight: FontWeight.w800, color: AppTheme.ink),
          ),
          const SizedBox(height: 2),
          Text(suggestion, style: AppTheme.sans(13, color: AppTheme.body).copyWith(height: 1.4)),
          const SizedBox(height: 8),
          Row(
            children: [
              if (guest != null && !row.alreadyKept) ...[
                Expanded(
                  flex: 3,
                  child: QeButton(
                    label: row.keepsForBigGroup ? 'Keep for #${guest.queueNumber}' : 'Call #${guest.queueNumber} to ${row.calledToNames}',
                    icon: row.keepsForBigGroup ? LucideIcons.lock : LucideIcons.bellRing,
                    size: QeSize.md,
                    fullWidth: true,
                    onPressed: onCall,
                  ),
                ),
                const SizedBox(width: 8),
              ],
              Expanded(
                flex: 2,
                child: QeButton(
                  label: 'Other guest',
                  variant: QeVariant.secondary,
                  size: QeSize.md,
                  fullWidth: true,
                  onPressed: onOtherGuest,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
