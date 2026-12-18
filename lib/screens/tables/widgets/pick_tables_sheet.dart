import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../config/app_theme.dart';
import '../../../models/cafe_table.dart';
import '../../../models/queue_entry.dart';
import '../../../providers/queue_provider.dart';
import '../../../providers/tables_provider.dart';
import '../../widgets/qe_ui.dart';
import 'table_actions_card.dart';
import 'table_sheets.dart';

/// Same limit as the server (CallGuestRequest): tables joined for one group.
const int maxTablesPerCall = 4;

/// Asks which free tables to hold for [entry] before calling them.
/// Returns the chosen table ids, an empty list to call without a table (Table management off, or a
/// cafe that has not added tables), or null when nothing may be called: the owner closed the sheet,
/// or every table is busy.
Future<List<int>?> pickTablesForCall(BuildContext context, WidgetRef ref, QueueEntry entry, {Set<int>? preselectedTableIds}) async {
  // Table management off (or settings unreadable): the plain call, "please come to the counter".
  final bool tableMode;
  try {
    tableMode = (await ref.read(settingsProvider.future)).tableModeEnabled;
  } catch (_) {
    return const [];
  }
  if (!tableMode || !context.mounted) return const [];

  final List<CafeTable> tables;
  try {
    tables = await ref.read(tablesProvider.future);
  } catch (_) {
    // Tables could not be read: the call itself must still work.
    return const [];
  }
  if (tables.isEmpty || !context.mounted) return const [];

  final free = [for (final t in tables) if (t.isFree) t];
  if (free.isEmpty) {
    // No guest is called before a table is free, so nobody hears "your table is ready" too early.
    final openTables = await qeConfirm(
      context,
      title: 'All tables are busy',
      message: 'Please free a table first, then call the next guest.',
      cancelLabel: 'OK',
      confirmLabel: 'Go to Tables',
      icon: LucideIcons.armchair,
    );
    if (openTables && context.mounted) context.go('/tables');
    return null;
  }
  // The suggested table(s) are ticked already, so a right suggestion is one more tap.
  final preselected = preselectedTableIds ?? suggestTablesForGuest(entry, free);
  return qeShowModal<List<int>>(context, builder: (_) => PickTablesSheet(entry: entry, freeTables: free, preselectedIds: preselected));
}

/// The tables to tick first when calling [entry]: the smallest free table the group fits, else the
/// biggest free table with the fewest others joined to it. Tables kept for another guest are skipped.
/// Empty when the free tables cannot seat the group.
Set<int> suggestTablesForGuest(QueueEntry entry, List<CafeTable> freeTables) {
  final usable = [for (final t in freeTables) if (!t.isKept || t.keptForEntryId == entry.id) t];
  final fits = [for (final t in usable) if (t.seats >= entry.partySize) t]..sort((a, b) => a.seats.compareTo(b.seats));
  if (fits.isNotEmpty) return {fits.first.id};
  if (usable.isEmpty) return const {};
  final biggest = [...usable]..sort((a, b) => b.seats.compareTo(a.seats));
  final joined = suggestTablesToJoin(biggest.first, entry.partySize, entry.id, usable);
  return joined.isEmpty ? const {} : {biggest.first.id, for (final t in joined) t.id};
}

/// The fewest other free tables to join to [fixed] so [partySize] guests fit, fewest spare seats on
/// a tie; tables kept for this guest count first, tables kept for another guest are never suggested.
/// Empty when [fixed] alone fits or no choice brings enough seats.
List<CafeTable> suggestTablesToJoin(CafeTable fixed, int partySize, int entryId, List<CafeTable> freeTables) {
  final missing = partySize - fixed.seats;
  if (missing <= 0) return const [];
  final options = [
    for (final t in freeTables)
      if (t.id != fixed.id && (!t.isKept || t.keptForEntryId == entryId)) t,
  ];
  List<CafeTable>? best;
  int bestSpare = 0;
  void tryPick(List<CafeTable> pick, int start) {
    final seats = pick.fold<int>(0, (sum, t) => sum + t.seats);
    if (seats >= missing) {
      final spare = seats - missing;
      if (best == null || pick.length < best!.length || (pick.length == best!.length && spare < bestSpare)) {
        best = [...pick];
        bestSpare = spare;
      }
      return;
    }
    if (pick.length >= maxTablesPerCall - 1) return;
    for (var i = start; i < options.length; i++) {
      tryPick([...pick, options[i]], i + 1);
    }
  }

  tryPick(const [], 0);
  return best ?? const [];
}

/// Free tables to pick for a called guest: tables the group fits come first, smallest first.
/// Several tables can be joined for a big group. With [fixedTable] (the table tapped on the Tables
/// screen, free or occupied) that table is always taken and only others can be added or removed.
class PickTablesSheet extends StatefulWidget {
  final QueueEntry entry;
  final List<CafeTable> freeTables;
  final CafeTable? fixedTable;
  final Set<int> preselectedIds;
  const PickTablesSheet({super.key, required this.entry, required this.freeTables, this.fixedTable, this.preselectedIds = const {}});

  @override
  State<PickTablesSheet> createState() => _PickTablesSheetState();
}

class _PickTablesSheetState extends State<PickTablesSheet> {
  late final Set<int> _chosen = {...widget.preselectedIds, if (widget.fixedTable != null) widget.fixedTable!.id};

  late final List<CafeTable> _ordered = _orderTables();

  /// The fixed table first, then tables the group fits (fewest empty seats first), then the smaller ones.
  List<CafeTable> _orderTables() {
    final party = widget.entry.partySize;
    final fixed = widget.fixedTable;
    final free = [for (final t in widget.freeTables) if (t.id != fixed?.id) t];
    final fits = [for (final t in free) if (t.seats >= party) t]..sort((a, b) => a.seats.compareTo(b.seats));
    final small = [for (final t in free) if (t.seats < party) t]..sort((a, b) => b.seats.compareTo(a.seats));
    return [?fixed, ...fits, ...small];
  }

  void _toggle(CafeTable table) {
    if (table.id == widget.fixedTable?.id) return;
    HapticFeedback.selectionClick();
    setState(() {
      if (!_chosen.remove(table.id) && _chosen.length < maxTablesPerCall) _chosen.add(table.id);
    });
  }

  /// "T7 is kept for #36." for each chosen table kept for another guest.
  List<String> _keptWarnings(List<CafeTable> chosen) => [
        for (final t in chosen)
          if (t.isKept && t.keptForEntryId != widget.entry.id) '${t.name} is kept for #${t.keptForQueueNumber ?? '-'}. Calling #${widget.entry.queueNumber} takes it from them.',
      ];

  @override
  Widget build(BuildContext context) {
    final entry = widget.entry;
    final fixed = widget.fixedTable;
    final chosenTables = [for (final t in _ordered) if (_chosen.contains(t.id)) t];
    final chosenSeats = chosenTables.fold<int>(0, (sum, t) => sum + t.seats);
    final names = chosenTables.map((t) => t.name).join(' + ');

    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      QeModalHeader(
        title: fixed == null ? 'Call #${entry.queueNumber} to a table' : 'Give ${fixed.name} to #${entry.queueNumber}',
        eyebrow: '${entry.displayName} · ${guestCountLabel(entry.partySize)}',
      ),
      Text(
          fixed == null
              ? 'The table is kept for this guest until you seat them. Pick two tables to join them for a big group.'
              : '${fixed.name} is always given${fixed.isOccupied ? ' (it is freed first)' : ''}. Tap other free tables to join them, or untick a suggested one.',
          style: AppTheme.sans(13, color: AppTheme.body).copyWith(height: 1.5)),
      const SizedBox(height: 14),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final table in _ordered)
          _TableChoiceChip(
            table: table,
            selected: _chosen.contains(table.id),
            fits: table.seats >= entry.partySize,
            keptForOther: table.isKept && table.keptForEntryId != entry.id,
            onTap: () => _toggle(table),
          ),
      ]),
      if (chosenTables.isNotEmpty && chosenSeats < entry.partySize) ...[
        const SizedBox(height: 10),
        Text('${guestCountLabel(entry.partySize)} for ${seatsLabel(chosenSeats)}. Add chairs or pick another table.',
            style: AppTheme.sans(12.5, weight: FontWeight.w600, color: AppTheme.amberText)),
      ],
      for (final warning in _keptWarnings(chosenTables)) ...[
        const SizedBox(height: 6),
        Text(warning, style: AppTheme.sans(12.5, weight: FontWeight.w600, color: AppTheme.amberText)),
      ],
      const SizedBox(height: 16),
      QeButton(
        label: chosenTables.isEmpty ? 'Pick a table' : 'Call to $names',
        icon: LucideIcons.bellRing,
        fullWidth: true,
        onPressed: chosenTables.isEmpty ? null : () => Navigator.of(context).pop<List<int>>([for (final t in chosenTables) t.id]),
      ),
      if (fixed == null) ...[
        const SizedBox(height: 10),
        QeButton(
          label: 'Call without table',
          variant: QeVariant.secondary,
          fullWidth: true,
          onPressed: () => Navigator.of(context).pop<List<int>>(const []),
        ),
      ],
    ]);
  }
}

/// "Change table": the group's tables now are ticked first, then the free tables. The owner unticks
/// the tables the guests leave and ticks the new ones. Pops the chosen table ids, or null when closed.
class MoveTablesSheet extends StatefulWidget {
  /// "#40 Shah" or "Walk-in".
  final String guestLabel;
  final int? partySize;
  /// The queue guest the tables are held or seated for; null for a walk-in.
  final int? entryId;
  final List<CafeTable> currentTables;
  final List<CafeTable> freeTables;
  const MoveTablesSheet({
    super.key,
    required this.guestLabel,
    required this.partySize,
    this.entryId,
    required this.currentTables,
    required this.freeTables,
  });

  @override
  State<MoveTablesSheet> createState() => _MoveTablesSheetState();
}

class _MoveTablesSheetState extends State<MoveTablesSheet> {
  late final Set<int> _current = {for (final t in widget.currentTables) t.id};
  late final Set<int> _chosen = {..._current};

  /// The group's tables first, then free tables the group fits (smallest first), then the smaller ones.
  late final List<CafeTable> _ordered = () {
    final party = widget.partySize ?? 0;
    final free = [for (final t in widget.freeTables) if (!_current.contains(t.id)) t];
    final fits = [for (final t in free) if (t.seats >= party) t]..sort((a, b) => a.seats.compareTo(b.seats));
    final small = [for (final t in free) if (t.seats < party) t]..sort((a, b) => b.seats.compareTo(a.seats));
    return [...widget.currentTables, ...fits, ...small];
  }();

  void _toggle(CafeTable table) {
    HapticFeedback.selectionClick();
    setState(() {
      if (!_chosen.remove(table.id) && _chosen.length < maxTablesPerCall) _chosen.add(table.id);
    });
  }

  bool _isKeptForOther(CafeTable t) => t.isKept && t.keptForEntryId != widget.entryId;

  /// "NOW AT" (the group's tables), "FREE TABLES", then "KEPT FOR A BIG GROUP" apart, so an empty but
  /// saved table is not taken for a free one.
  List<({String title, List<CafeTable> tables})> _sections() => [
        (title: 'NOW AT', tables: [for (final t in _ordered) if (_current.contains(t.id)) t]),
        (title: 'FREE TABLES', tables: [for (final t in _ordered) if (!_current.contains(t.id) && !_isKeptForOther(t)) t]),
        (title: 'KEPT FOR A BIG GROUP', tables: [for (final t in _ordered) if (!_current.contains(t.id) && _isKeptForOther(t)) t]),
      ];

  @override
  Widget build(BuildContext context) {
    final party = widget.partySize;
    final chosenTables = [for (final t in _ordered) if (_chosen.contains(t.id)) t];
    final chosenSeats = chosenTables.fold<int>(0, (sum, t) => sum + t.seats);
    final unchanged = _chosen.length == _current.length && _chosen.containsAll(_current);
    final names = chosenTables.map((t) => t.name).join(' + ');

    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      QeModalHeader(
        title: 'Move ${widget.guestLabel}',
        eyebrow: [if (party != null) guestCountLabel(party), 'now at ${widget.currentTables.map((t) => t.name).join(' + ')}'].join(' · '),
      ),
      Text('Untick the tables they leave and tick the new ones. The guest gets no message.',
          style: AppTheme.sans(13, color: AppTheme.body).copyWith(height: 1.5)),
      const SizedBox(height: 14),
      for (final section in _sections())
        if (section.tables.isNotEmpty) ...[
          Text(section.title, style: AppTheme.sans(12, weight: FontWeight.w800, color: AppTheme.muted).copyWith(letterSpacing: 0.4)),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final table in section.tables)
              _TableChoiceChip(
                table: table,
                selected: _chosen.contains(table.id),
                fits: party == null || table.seats >= party,
                keptForOther: _isKeptForOther(table),
                note: _current.contains(table.id) ? 'Now' : null,
                onTap: () => _toggle(table),
              ),
          ]),
          const SizedBox(height: 14),
        ],
      if (widget.freeTables.isEmpty)
        Text('No other table is free right now.', style: AppTheme.sans(12.5, color: AppTheme.muted)),
      if (party != null && chosenTables.isNotEmpty && chosenSeats < party) ...[
        const SizedBox(height: 10),
        Text('${guestCountLabel(party)} for ${seatsLabel(chosenSeats)}. Add chairs or pick another table.',
            style: AppTheme.sans(12.5, weight: FontWeight.w600, color: AppTheme.amberText)),
      ],
      for (final t in chosenTables)
        if (_isKeptForOther(t)) ...[
          const SizedBox(height: 6),
          Text('${t.name} is kept for #${t.keptForQueueNumber ?? '-'}. Moving here takes it from them.',
              style: AppTheme.sans(12.5, weight: FontWeight.w600, color: AppTheme.amberText)),
        ],
      const SizedBox(height: 16),
      QeButton(
        label: chosenTables.isEmpty ? 'Pick a table' : 'Move to $names',
        icon: LucideIcons.arrowRightLeft,
        fullWidth: true,
        onPressed: chosenTables.isEmpty || unchanged ? null : () => Navigator.of(context).pop<List<int>>([for (final t in chosenTables) t.id]),
      ),
    ]);
  }
}

/// One table: name and seats, "Kept #36" when kept for another guest; dimmed when the group does not fit it alone.
class _TableChoiceChip extends StatelessWidget {
  final CafeTable table;
  final bool selected;
  final bool fits;
  final bool keptForOther;
  /// A short line under the seats, e.g. "Now" for the group's current table.
  final String? note;
  final VoidCallback onTap;
  const _TableChoiceChip({required this.table, required this.selected, required this.fits, required this.keptForOther, this.note, required this.onTap});

  @override
  Widget build(BuildContext context) => Semantics(
        button: true,
        selected: selected,
        label: '${table.name}, ${seatsLabel(table.seats)}${keptForOther ? ', kept for #${table.keptForQueueNumber ?? '-'}' : ''}${note != null ? ', $note' : ''}',
        excludeSemantics: true,
        child: QePressable(
          scale: 0.95,
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            width: 88,
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            decoration: BoxDecoration(
              color: selected ? AppTheme.brown : (fits ? AppTheme.greenBg : AppTheme.sand),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: selected ? AppTheme.brown : AppTheme.border),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(table.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: AppTheme.sans(15, weight: FontWeight.w800, color: selected ? Colors.white : AppTheme.ink)),
              Text(seatsLabel(table.seats),
                  style: AppTheme.sans(11.5, weight: FontWeight.w600, color: selected ? Colors.white : AppTheme.body)),
              if (keptForOther)
                Text('Kept #${table.keptForQueueNumber ?? '-'}',
                    style: AppTheme.sans(11, weight: FontWeight.w700, color: selected ? Colors.white : AppTheme.amberText)),
              if (note != null)
                Text(note!, style: AppTheme.sans(11, weight: FontWeight.w700, color: selected ? Colors.white : AppTheme.brown)),
            ]),
          ),
        ),
      );
}
