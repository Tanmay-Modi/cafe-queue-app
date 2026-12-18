import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../config/app_theme.dart';
import '../../models/cafe_table.dart';
import '../../models/queue_entry.dart';
import '../../providers/auth_provider.dart';
import '../../providers/queue_provider.dart';
import '../../providers/tables_provider.dart';
import '../widgets/live_refresh.dart';
import '../widgets/qe_ui.dart';
import '../widgets/shared.dart';
import '../widgets/undo_snack_bar.dart';
import 'widgets/give_table_sheet.dart';
import 'widgets/pick_tables_sheet.dart';
import 'widgets/table_actions_card.dart';
import 'widgets/table_sheets.dart';

/// Sitting longer than this turns the timer amber, and twice as long turns it red.
const int longSittingMinutes = 45;

/// The Tables tab: every table with its status and how long guests have sat.
/// Tap a table to see whose turn it is (call, keep for a big group, or call to joined tables),
/// seat walk-ins, free it, block it, or change it.
class TablesScreen extends ConsumerStatefulWidget {
  const TablesScreen({super.key});

  @override
  ConsumerState<TablesScreen> createState() => _TablesScreenState();
}

class _TablesScreenState extends ConsumerState<TablesScreen> with WidgetsBindingObserver, RouteAware, LiveRefresh {
  @override
  void liveRefresh() {
    if (ref.read(tablesProvider).hasValue) ref.read(tablesProvider.notifier).silentRefresh();
    // The line under the tables shows passes and the locked turn, so it stays fresh too.
    if (ref.read(queueProvider).hasValue) ref.read(queueProvider.notifier).silentRefresh();
  }

  Future<void> _openAddTable() async {
    final added = await qeShowModal<CafeTable>(context, builder: (_) => const TableFormSheet());
    if (added != null && mounted) AppSnackBar.success(context, '${added.name} added.');
  }

  @override
  Widget build(BuildContext context) {
    final tablesAsync = ref.watch(tablesProvider);
    final hasTables = tablesAsync.valueOrNull?.isNotEmpty ?? false;
    final account = ref.watch(appAccountProvider);

    return Scaffold(
      backgroundColor: AppTheme.cream,
      appBar: QePageHeader(
        title: 'Tables',
        subtitle: account.canManageQueue && account.canManageTables
            ? 'Table free? Tap it. We tell you who is next.'
            : account.canManageTables
                ? 'Seat walk-ins, and free tables when guests leave.'
                : 'See which tables are free. Call guests from the Queue tab.',
        showBack: false,
        titleSize: 22,
        actions: [
          // Only the owner sets up tables.
          if (hasTables && account.isOwner) QeIconButton(icon: LucideIcons.plus, label: 'Add table', tone: QeTone.light, onTap: _openAddTable),
        ],
      ),
      body: tablesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator(color: AppTheme.brown)),
        error: (e, _) => _errorView(e),
        data: (tables) => tables.isEmpty ? _emptyView() : _tableGrid(tables),
      ),
      bottomNavigationBar: const BottomNav(currentIndex: 2),
    );
  }

  Widget _emptyView() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ref.watch(appAccountProvider).isOwner
              ? QeEmptyCard(
                  icon: LucideIcons.armchair,
                  title: 'Add your tables',
                  message: 'Add each table once with its seats. Then tap a table to seat guests or free it, and the app keeps time for you.',
                  actions: [QeButton(label: 'Add Table', icon: LucideIcons.plus, size: QeSize.md, onPressed: _openAddTable)],
                )
              : const QeEmptyCard(
                  icon: LucideIcons.armchair,
                  title: 'No tables yet',
                  message: 'The owner adds the tables. They show here as soon as they are added.',
                ),
        ),
      );

  Widget _errorView(Object e) {
    scheduleRetry(() => ref.read(tablesProvider.notifier).refresh());
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: QeEmptyCard(
          icon: LucideIcons.wifiOff,
          title: 'Could not load tables',
          message: 'Retrying automatically...',
          actions: [
            QeButton(
              label: 'Retry Now',
              size: QeSize.md,
              onPressed: () => ref.read(tablesProvider.notifier).refresh(),
            ),
          ],
        ),
      ),
    );
  }

  Widget _tableGrid(List<CafeTable> tables) {
    final free = tables.where((t) => t.isFree).length;
    final held = tables.where((t) => t.isHeld).length;
    final occupied = tables.where((t) => t.isOccupied).length;
    final blocked = tables.where((t) => t.isBlocked).length;

    return RefreshIndicator(
      color: AppTheme.brown,
      onRefresh: () => ref.read(tablesProvider.notifier).refresh(),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
            sliver: SliverToBoxAdapter(
              child: Wrap(spacing: 8, runSpacing: 8, children: [
                _CountChip(label: '$free free', color: AppTheme.green, bg: AppTheme.greenBg),
                if (held > 0) _CountChip(label: '$held held', color: AppTheme.blueText, bg: AppTheme.blueBg),
                _CountChip(label: '$occupied occupied', color: AppTheme.brown, bg: AppTheme.accentSoft),
                if (blocked > 0) _CountChip(label: '$blocked blocked', color: AppTheme.muted, bg: AppTheme.sand),
              ]),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
            sliver: SliverGrid(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 128,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.92,
              ),
              delegate: SliverChildBuilderDelegate(
                (context, i) => _TableTile(table: tables[i], onTap: () => _openTableActions(tables[i])),
                childCount: tables.length,
              ),
            ),
          ),
          const SliverPadding(padding: EdgeInsets.fromLTRB(16, 0, 16, 24), sliver: SliverToBoxAdapter(child: _WaitingLine())),
        ],
      ),
    );
  }

  /// The actions that fit the table's status, in one card.
  Future<void> _openTableActions(CafeTable table) async {
    final choice = await qeShowModal<TableActionChoice>(context, builder: (ctx) => TableActionsCard(table: table));
    if (choice == null || !mounted) return;

    final tables = ref.read(tablesProvider.notifier);
    switch (choice.action) {
      case TableAction.seatWalkIn:
        final seated = await qeShowModal<CafeTable>(context, builder: (_) => SeatWalkInSheet(table: table));
        if (seated != null && mounted) AppSnackBar.success(context, 'Guests seated at ${seated.name}.');
      case TableAction.free:
        await _runTableAction(
            () => tables.freeTable(table.id), table.isJoinedSitting ? '${table.sittingGroupNames} are free.' : '${table.name} is free.');
      case TableAction.block:
        await _runTableAction(() => tables.blockTable(table.id), '${table.name} is blocked.');
      case TableAction.unblock:
        await _runTableAction(() => tables.unblockTable(table.id), '${table.name} is open again.');
      case TableAction.edit:
        final saved = await qeShowModal<CafeTable>(context, builder: (_) => TableFormSheet(table: table));
        if (saved != null && mounted) AppSnackBar.success(context, '${saved.name} saved.');
      case TableAction.remove:
        await _removeTable(table);
      case TableAction.giveToGuest:
        await _giveTableToGuest(table, choice.guest!, choice.tableNames ?? table.name);
      case TableAction.keepForGuest:
        await _keepTableForGuest(table, choice.guest!);
      case TableAction.giveToOtherGuest:
        final guest = await qeShowModal<TableGuestChoice>(context, builder: (_) => GiveTableSheet(table: table));
        if (guest != null && mounted) await _giveTableWithPickedTables(table, guest);
      case TableAction.seatHeldGuest:
        await _runGuestAction(() => ref.read(queueProvider.notifier).seat(table.heldForEntryId!), '#${table.heldForQueueNumber} seated at ${table.name}.');
      case TableAction.noShowHeldGuest:
        await _markHeldGuestNoShow(table);
      case TableAction.changeTable:
        await _changeTable(table);
    }
  }

  /// Gives the table to the guest (the server frees it first and adds tables kept for them), with the undo bar.
  Future<void> _giveTableToGuest(CafeTable table, TableGuestChoice guest, String tableNames) async {
    final messenger = ScaffoldMessenger.of(context);
    final queue = ref.read(queueProvider.notifier);
    final tables = ref.read(tablesProvider.notifier);
    try {
      final result = await tables.giveToGuest(table.id, guest.queueEntryId);
      // The server may join more free tables for a big group; its answer names them all.
      final calledTo = result.entry.tableNames.isEmpty ? tableNames : result.entry.tableNames.join(' + ');
      UndoSnackBar.show(
        messenger,
        message: '${guest.label} called to $calledTo.',
        onUndo: () async {
          await queue.undoCall(guest.queueEntryId);
          await tables.reload();
        },
        visibleFor: result.undoWindow,
        messageHoldSeconds: result.messageHoldSeconds,
      );
    } catch (e) {
      if (mounted) showTableActionError(context, ref, e);
    }
  }

  /// "Other guest": the owner ticks the tables for the chosen guest (the tapped one plus the
  /// suggested fewest free tables), then the guest is called to exactly those, with the undo bar.
  /// An occupied tapped table is freed first.
  Future<void> _giveTableWithPickedTables(CafeTable table, TableGuestChoice guest) async {
    final messenger = ScaffoldMessenger.of(context);
    final queue = ref.read(queueProvider.notifier);
    final tables = ref.read(tablesProvider.notifier);
    final entry = (ref.read(queueProvider).valueOrNull ?? const <QueueEntry>[]).where((e) => e.id == guest.queueEntryId).firstOrNull;
    final allTables = ref.read(tablesProvider).valueOrNull ?? const <CafeTable>[];
    if (entry == null) {
      // The line is not loaded here: the server picks the tables.
      await _giveTableToGuest(table, guest, table.name);
      return;
    }
    final free = [for (final t in allTables) if (t.isFree && t.id != table.id) t];
    final picked = await qeShowModal<List<int>>(
      context,
      builder: (_) => PickTablesSheet(
        entry: entry,
        freeTables: free,
        fixedTable: table,
        preselectedIds: {for (final t in suggestTablesToJoin(table, entry.partySize, entry.id, free)) t.id},
      ),
    );
    if (picked == null || picked.isEmpty || !mounted) return;
    try {
      if (table.isOccupied) await tables.freeTable(table.id);
      final result = await queue.call(entry.id, tableIds: picked);
      await tables.reload();
      final names = result.entry.tableNames.isNotEmpty
          ? result.entry.tableNames.join(' + ')
          : [for (final t in [table, ...free]) if (picked.contains(t.id)) t.name].join(' + ');
      UndoSnackBar.show(
        messenger,
        message: '${guest.label} called to $names.',
        onUndo: () async {
          await queue.undoCall(guest.queueEntryId);
          await tables.reload();
        },
        visibleFor: result.undoWindow,
        messageHoldSeconds: result.messageHoldSeconds,
      );
    } catch (e) {
      if (mounted) showTableActionError(context, ref, e);
    }
  }

  /// "Change table": the owner picks the tables the guests move to (their joined tables come along);
  /// the left tables become free and the guest gets no message.
  Future<void> _changeTable(CafeTable table) async {
    final tables = ref.read(tablesProvider.notifier);
    // Fresh from the server, so a table taken on another phone is not offered as free.
    await tables.reload();
    if (!mounted) return;
    final all = ref.read(tablesProvider).valueOrNull ?? const <CafeTable>[];
    final groupNames = {table.name, ...table.joinedTables};
    final current = [for (final t in all) if (groupNames.contains(t.name)) t];
    final label = table.isHeld ? '#${table.heldForQueueNumber ?? '-'}' : 'guests at ${table.sittingGroupNames}';
    final picked = await qeShowModal<List<int>>(
      context,
      builder: (_) => MoveTablesSheet(
        guestLabel: label,
        partySize: table.partySize,
        entryId: table.heldForEntryId,
        currentTables: current.isEmpty ? [table] : current,
        freeTables: [for (final t in all) if (t.isFree) t],
      ),
    );
    if (picked == null || !mounted) return;
    try {
      final moved = await tables.moveGuests(table.id, picked);
      final names = moved.map((t) => t.name).join(' + ');
      if (mounted) AppSnackBar.success(context, '${label[0].toUpperCase()}${label.substring(1)} moved to $names.');
    } catch (e) {
      if (mounted) showTableActionError(context, ref, e);
    }
  }

  /// Marks the guest a held table waits for as no-show, with the undo bar: Undo brings them back with
  /// their tables when those are still free.
  Future<void> _markHeldGuestNoShow(CafeTable table) async {
    final messenger = ScaffoldMessenger.of(context);
    final queue = ref.read(queueProvider.notifier);
    final tables = ref.read(tablesProvider.notifier);
    final entryId = table.heldForEntryId!;
    QueueEntry? restored;
    try {
      final result = await queue.noShow(entryId);
      await tables.reload();
      UndoSnackBar.show(
        messenger,
        message: '#${table.heldForQueueNumber} marked as no-show. ${table.name} is free.',
        onUndo: () async {
          restored = await queue.restore(entryId);
          await tables.reload();
        },
        visibleFor: result.undoWindow,
        messageHoldSeconds: result.messageHoldSeconds,
        warningAfterUndo: () => restored == null ? null : buildNoTableAfterRestoreWarning(restored!, tableMode: true),
      );
    } catch (e) {
      if (!mounted) return;
      await tables.reload();
      if (mounted) AppSnackBar.error(context, 'Could not update this guest. The tables have been refreshed.');
    }
  }

  /// Keeps the table for a big group whose turn is locked (freeing it first when guests are leaving).
  Future<void> _keepTableForGuest(CafeTable table, TableGuestChoice guest) async {
    try {
      final kept = await ref.read(tablesProvider.notifier).keepForGuest(table.id, guest.queueEntryId);
      final seats = kept.keptSeatsReady != null && kept.keptForPartySize != null ? ' (${kept.keptSeatsReady}/${kept.keptForPartySize} seats)' : '';
      if (mounted) AppSnackBar.success(context, '${table.name} kept for ${guest.label}$seats.');
    } catch (e) {
      if (mounted) showTableActionError(context, ref, e);
    }
  }

  /// Seats or releases the guest a held table is kept for; the server moves the table with them.
  Future<void> _runGuestAction(Future<Object> Function() run, String doneMessage) async {
    try {
      await run();
      await ref.read(tablesProvider.notifier).reload();
      if (mounted) AppSnackBar.success(context, doneMessage);
    } catch (e) {
      if (!mounted) return;
      await ref.read(tablesProvider.notifier).reload();
      if (mounted) AppSnackBar.error(context, 'Could not update this guest. The tables have been refreshed.');
    }
  }

  Future<void> _runTableAction(Future<CafeTable> Function() run, String doneMessage) async {
    try {
      await run();
      if (mounted) AppSnackBar.success(context, doneMessage);
    } catch (e) {
      if (mounted) showTableActionError(context, ref, e);
    }
  }

  Future<void> _removeTable(CafeTable table) async {
    final ok = await qeConfirm(
      context,
      title: 'Remove ${table.name}?',
      message: 'The table leaves this screen. Times already recorded for it are kept.',
      confirmLabel: 'Remove',
      destructive: true,
      icon: LucideIcons.trash2,
    );
    if (!ok || !mounted) return;
    try {
      await ref.read(tablesProvider.notifier).deleteTable(table.id);
      if (mounted) AppSnackBar.success(context, '${table.name} removed.');
    } catch (e) {
      if (mounted) showTableActionError(context, ref, e);
    }
  }
}

/// Colours of a tile: green free, blue held for a called guest, copper outline when kept for a big
/// group, copper occupied (amber, then red, the longer guests sit), grey blocked.
({Color bg, Color fg, Color border}) _tableColours(CafeTable table) {
  if (table.isBlocked) return (bg: AppTheme.sand, fg: AppTheme.muted, border: AppTheme.border);
  if (table.isHeld) return (bg: AppTheme.blueBg, fg: AppTheme.blueText, border: const Color(0x402563EB));
  if (table.isKept) return (bg: AppTheme.accentSoft, fg: AppTheme.brown, border: AppTheme.brown);
  if (table.isFree) return (bg: AppTheme.greenBg, fg: AppTheme.green, border: const Color(0x4015803D));
  final minutes = table.occupiedMinutes ?? 0;
  if (minutes >= longSittingMinutes * 2) return (bg: AppTheme.redBg, fg: AppTheme.redText, border: const Color(0x40DC2626));
  if (minutes >= longSittingMinutes) return (bg: AppTheme.amberBg, fg: AppTheme.amberText, border: const Color(0x40B45309));
  return (bg: AppTheme.accentSoft, fg: AppTheme.brown, border: const Color(0x40B85D28));
}

class _TableTile extends StatelessWidget {
  final CafeTable table;
  final VoidCallback onTap;
  const _TableTile({required this.table, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final colours = _tableColours(table);
    final statusLine = switch (table.status) {
      'occupied' => sittingTimeLabel(table.occupiedMinutes ?? 0),
      'held' => 'Called',
      'blocked' => 'Blocked',
      // "Kept", not "For": the table is empty and only saved for a waiting big group.
      _ when table.isKept => 'Kept #${table.keptForQueueNumber} · ${table.keptSeatsReady ?? table.seats}/${table.keptForPartySize ?? '-'}',
      _ => 'Free',
    };
    final guests = !table.isJoinedGroup && (table.isOccupied || table.isHeld) && table.partySize != null ? ' · ${table.partySize} in' : '';
    // A tile is narrow: a joined group's other tables go short on the seats line ("4 seats · +T2 +T3").
    final joined = table.isJoinedGroup ? ' · ${table.joinedTables.map((name) => '+$name').join(' ')}' : '';
    final hasGuest = table.isOccupied || table.isHeld;

    return Semantics(
      button: true,
      label: '${table.name}, ${seatsLabel(table.seats)}, ${hasGuest ? '${table.guestLabel}, ' : ''}$statusLine',
      excludeSemantics: true,
      child: QePressable(
        scale: 0.95,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: colours.bg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: colours.border, width: table.isKept ? 2 : 1),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(table.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.sans(18, weight: FontWeight.w800, color: AppTheme.ink)),
            const SizedBox(height: 2),
            Text('${seatsLabel(table.seats)}$guests$joined',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: AppTheme.sans(11.5, weight: FontWeight.w600, color: AppTheme.body)),
            // Who sits here or is called here: "#9 Desai" or "Walk-in".
            if (hasGuest) ...[
              const SizedBox(height: 4),
              Text(table.guestLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.sans(13, weight: FontWeight.w800, color: AppTheme.ink)),
            ],
            const Spacer(),
            Row(children: [
              Icon(
                switch (table.status) {
                  'occupied' => LucideIcons.timer,
                  'held' => LucideIcons.bellRing,
                  'blocked' => LucideIcons.ban,
                  _ when table.isKept => LucideIcons.bookmark,
                  _ => LucideIcons.circleCheck,
                },
                size: 14,
                color: colours.fg,
              ),
              const SizedBox(width: 5),
              Flexible(
                child: Text(statusLine,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: AppTheme.mono(12.5, weight: FontWeight.w800, color: colours.fg)),
              ),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _CountChip extends StatelessWidget {
  final String label;
  final Color color;
  final Color bg;
  const _CountChip({required this.label, required this.color, required this.bg});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
        child: Text(label, style: AppTheme.sans(12, weight: FontWeight.w700, color: color)),
      );
}

/// The line under the tables, in token order: who waits, their group, and the big group whose turn
/// is locked (free tables are kept for them). Opens the Queue tab for anything else.
class _WaitingLine extends ConsumerWidget {
  const _WaitingLine();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final waiting = [
      for (final e in ref.watch(queueProvider).valueOrNull ?? const <QueueEntry>[])
        if (e.status == 'waiting' || e.status == 'next') e,
    ];

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: Text('LINE (${waiting.length})',
              style: AppTheme.sans(11.5, weight: FontWeight.w800, color: AppTheme.muted).copyWith(letterSpacing: 0.6)),
        ),
        if (ref.watch(appAccountProvider).canManageQueue)
          TextButton(onPressed: () => context.go('/queue'), child: Text('Open queue', style: AppTheme.sans(13, weight: FontWeight.w700, color: AppTheme.brown))),
      ]),
      if (waiting.isEmpty)
        Text('Nobody is waiting.', style: AppTheme.sans(13, color: AppTheme.muted))
      else
        for (final entry in waiting) _LineRow(entry: entry),
    ]);
  }
}

class _LineRow extends StatelessWidget {
  final QueueEntry entry;
  const _LineRow({required this.entry});

  @override
  Widget build(BuildContext context) {
    final locked = entry.turnLocked;
    final detail = locked
        ? 'Turn locked · tables are kept for them'
        : entry.passedCount > 0
            ? 'Passed ${entry.passedCount} of $maxPassesBeforeLock'
            : 'Waiting';
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: locked ? AppTheme.accentSoft : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: locked ? AppTheme.brown : AppTheme.border, width: locked ? 1.5 : 1),
      ),
      child: Row(children: [
        Expanded(
          child: Text('${guestLabel(entry.queueNumber, entry.customerName)} · ${guestCountLabel(entry.partySize)}',
              maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.sans(14, weight: FontWeight.w700, color: AppTheme.ink)),
        ),
        const SizedBox(width: 8),
        Text(detail, style: AppTheme.sans(12, weight: FontWeight.w700, color: locked ? AppTheme.brown : AppTheme.muted)),
      ]),
    );
  }
}
