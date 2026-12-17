import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../config/app_theme.dart';
import '../../../models/cafe_table.dart';
import '../../../models/queue_entry.dart';
import '../../../providers/queue_provider.dart';
import '../../../providers/tables_provider.dart';
import '../../widgets/qe_ui.dart';
import 'table_actions_card.dart';
import 'table_sheets.dart';

/// "Give to someone else": the owner's own choice. Waiting guests in line order; a guest who fits the
/// table, or fits once free tables are joined to it, is chosen by tapping the row or its Call button.
/// The owner then ticks the tables on the next sheet. Groups bigger than all free tables show "Too big".
class GiveTableSheet extends ConsumerWidget {
  final CafeTable table;
  const GiveTableSheet({super.key, required this.table});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final waiting = [
      for (final e in ref.watch(queueProvider).valueOrNull ?? const <QueueEntry>[])
        if (e.status == 'waiting' || e.status == 'next') e,
    ];
    final otherFree = [
      for (final t in ref.watch(tablesProvider).valueOrNull ?? const <CafeTable>[])
        if (t.id != table.id && t.isFree) t,
    ];
    // Seats this table can reach once the owner ticks the other free tables (kept ones too) on the next sheet.
    final joinableSeats = table.seats + otherFree.fold<int>(0, (sum, t) => sum + t.seats);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        QeModalHeader(title: 'Give ${table.name} to someone else', eyebrow: '${seatsLabel(table.seats)} · in line order'),
        if (waiting.isEmpty)
          Text('Nobody is waiting in line.', style: AppTheme.sans(13, color: AppTheme.muted))
        else
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.5),
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: waiting.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, i) => _GuestRow(entry: waiting[i], fits: waiting[i].partySize <= joinableSeats, joinsTables: waiting[i].partySize > table.seats),
            ),
          ),
      ],
    );
  }
}

class _GuestRow extends StatelessWidget {
  final QueueEntry entry;
  final bool fits;

  /// True when the group needs free tables joined to this one.
  final bool joinsTables;
  const _GuestRow({required this.entry, required this.fits, required this.joinsTables});

  @override
  Widget build(BuildContext context) {
    final label = guestLabel(entry.queueNumber, entry.customerName);
    void choose() => Navigator.of(context).pop<TableGuestChoice>((queueEntryId: entry.id, label: label));
    return Opacity(
      opacity: fits ? 1 : 0.6,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: fits ? choose : null,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppTheme.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: AppTheme.sans(14.5, weight: FontWeight.w700, color: AppTheme.ink),
                    ),
                    Text(
                      [guestCountLabel(entry.partySize), if (entry.turnLocked) 'turn locked', if (fits && joinsTables) 'joins free tables'].join(' · '),
                      style: AppTheme.sans(12, color: entry.turnLocked ? AppTheme.brown : AppTheme.muted),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (fits)
                QeButton(label: 'Call', variant: QeVariant.secondary, size: QeSize.sm, onPressed: choose)
              else
                Text(
                  'Too big',
                  style: AppTheme.sans(12.5, weight: FontWeight.w700, color: AppTheme.muted),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
