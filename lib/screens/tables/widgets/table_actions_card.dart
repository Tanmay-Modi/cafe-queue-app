import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import '../../../config/app_theme.dart';
import '../../../models/app_account.dart';
import '../../../models/cafe_table.dart';
import '../../../models/queue_entry.dart';
import '../../../models/table_next_action.dart';
import '../../../providers/auth_provider.dart';
import '../../../providers/providers.dart';
import '../../../providers/queue_provider.dart';
import '../../widgets/qe_ui.dart';
import 'table_sheets.dart';
import '../../widgets/ai_call_badge.dart';

/// What the owner picked on a table's card.
enum TableAction {
  seatWalkIn,
  free,
  block,
  unblock,
  edit,
  remove,
  giveToGuest,
  keepForGuest,
  giveToOtherGuest,
  seatHeldGuest,
  noShowHeldGuest,
  changeTable,
}

/// A guest picked for a table: their id and "#2 Desai" for messages.
typedef TableGuestChoice = ({int queueEntryId, String label});

/// The chosen action, with the guest for [TableAction.giveToGuest] and [TableAction.keepForGuest]
/// and, for joined tables, all the table names ("T3 + T1").
typedef TableActionChoice = ({TableAction action, TableGuestChoice? guest, String? tableNames});

/// "42 min" or "1 h 05".
String sittingTimeLabel(int minutes) {
  if (minutes < 60) return '$minutes min';
  return '${minutes ~/ 60} h ${(minutes % 60).toString().padLeft(2, '0')}';
}

/// "1 guest" / "4 guests".
String guestCountLabel(int n) => n == 1 ? '1 guest' : '$n guests';

/// The card opened by tapping a table. A free or occupied table also shows whose turn it is, with one
/// big button: call the guest who fits, keep the table for a big group, or call them to joined tables.
class TableActionsCard extends ConsumerStatefulWidget {
  final CafeTable table;
  const TableActionsCard({super.key, required this.table});

  @override
  ConsumerState<TableActionsCard> createState() => _TableActionsCardState();
}

class _TableActionsCardState extends ConsumerState<TableActionsCard> {
  Future<TableNextAction>? _nextAction;

  CafeTable get _table => widget.table;

  /// Who is signed in decides the buttons: a table manager frees and moves, a queue manager calls.
  AppAccount get _account => ref.read(appAccountProvider);

  /// Whose turn it is shows only to someone with both jobs: a queue manager calls from the Queue tab.
  bool get _showsTurn => _account.canManageQueue && _account.canManageTables;

  @override
  void initState() {
    super.initState();
    if ((_table.isFree || _table.isOccupied) && _showsTurn) {
      _nextAction = ref.read(apiServiceProvider).getTableNextAction(_table.id);
    }
  }

  void _pick(TableAction action, {TableGuestChoice? guest, String? tableNames}) =>
      Navigator.of(context).pop<TableActionChoice>((action: action, guest: guest, tableNames: tableNames));

  @override
  Widget build(BuildContext context) {
    final status = switch (_table.status) {
      'occupied' when _table.isJoinedSitting =>
        '${_table.guestLabel} · ${sittingTimeLabel(_table.occupiedMinutes ?? 0)} · with ${_table.joinedTables.join(' + ')}',
      'occupied' => '${_table.guestLabel} · occupied ${sittingTimeLabel(_table.occupiedMinutes ?? 0)}',
      'held' when _table.isJoinedGroup => 'Held for ${_table.guestLabel} · with ${_table.joinedTables.join(' + ')}',
      'held' => 'Held for ${_table.guestLabel}',
      'blocked' => 'Blocked',
      _ => 'Free',
    };

    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      QeModalHeader(title: _table.name, eyebrow: '${seatsLabel(_table.seats)} · $status'),
      if (_nextAction != null) ...[
        _nextActionSection(),
        const SizedBox(height: 14),
      ],
      ..._statusButtonsForAccount(),
      if (_account.isOwner) ...[
        const SizedBox(height: 10),
        _editRemoveRow(),
      ],
    ]);
  }

  /// The status buttons this person may use; a note when none is left (e.g. a free table for a table manager).
  List<Widget> _statusButtonsForAccount() {
    final account = _account;
    final buttons = account.isOwner ? _statusButtons() : _staffStatusButtons(account);
    if (buttons.isNotEmpty || _nextAction != null) return buttons;
    return [
      Text(_staffNoteWithoutButtons(account), style: AppTheme.sans(13, color: AppTheme.body).copyWith(height: 1.5)),
    ];
  }

  /// Why a staff member has no button here, and where that work is done.
  String _staffNoteWithoutButtons(AppAccount account) {
    if (_table.isBlocked || account.canManageTables) return 'Only the owner can change this table.';
    if (_table.isFree) return '${_table.name} is free. Call a guest to it from the Queue tab.';
    if (_table.isHeld) return 'Waiting for #${_table.heldForQueueNumber ?? '-'}. Seat them or mark no-show from the Queue tab.';
    return 'The table manager frees this table when the guests leave.';
  }

  /// Staff buttons: only the table manager has them (walk-ins, seating, freeing, moving); a queue manager just looks.
  List<Widget> _staffStatusButtons(AppAccount account) {
    final buttons = <Widget>[];
    void add(Widget button) {
      if (buttons.isNotEmpty) buttons.add(const SizedBox(height: 10));
      buttons.add(button);
    }

    // A queue manager only looks at tables: calling, seating and no-show are on the Queue tab.
    if (!account.canManageTables) return buttons;
    if (_table.isHeld) {
      final token = '#${_table.heldForQueueNumber ?? '-'}';
      add(_heldGuestNote());
      add(QeButton(label: 'Seat $token', icon: LucideIcons.armchair, fullWidth: true, onPressed: () => _pick(TableAction.seatHeldGuest)));
      if (account.canManageQueue) {
        add(QeButton(label: 'No-show $token', icon: LucideIcons.userX, variant: QeVariant.secondary, fullWidth: true, onPressed: () => _pick(TableAction.noShowHeldGuest)));
      }
      add(_changeTableButton());
    } else if (_table.isFree) {
      if (!account.canManageQueue) {
        add(Text('${_table.name} is free. Seat a walk-in, or the queue manager calls the next guest.',
            style: AppTheme.sans(13, color: AppTheme.body).copyWith(height: 1.5)));
      }
      add(QeButton(label: 'Seat Walk-in', icon: LucideIcons.armchair, variant: QeVariant.secondary, fullWidth: true, onPressed: () => _pick(TableAction.seatWalkIn)));
    } else if (_table.isOccupied && account.canManageTables) {
      add(QeButton(
        label: _table.isJoinedSitting ? 'Free ${_table.sittingGroupNames}' : 'Free',
        icon: LucideIcons.circleCheck,
        variant: QeVariant.secondary,
        fullWidth: true,
        onPressed: () => _pick(TableAction.free),
      ));
      add(_changeTableButton());
    }
    return buttons;
  }

  List<Widget> _statusButtons() {
    if (_table.isHeld) {
      final token = '#${_table.heldForQueueNumber ?? '-'}';
      return [
        _heldGuestNote(),
        const SizedBox(height: 12),
        QeButton(label: 'Seat $token', icon: LucideIcons.armchair, fullWidth: true, onPressed: () => _pick(TableAction.seatHeldGuest)),
        const SizedBox(height: 10),
        QeButton(
          label: 'No-show $token',
          icon: LucideIcons.userX,
          variant: QeVariant.secondary,
          fullWidth: true,
          onPressed: () => _pick(TableAction.noShowHeldGuest),
        ),
        const SizedBox(height: 10),
        _changeTableButton(),
      ];
    }
    if (_table.isFree) {
      return [
        QeButton(
          label: 'Seat Walk-in',
          icon: LucideIcons.armchair,
          variant: QeVariant.secondary,
          fullWidth: true,
          onPressed: () => _pick(TableAction.seatWalkIn),
        ),
        const SizedBox(height: 10),
        QeButton(label: 'Block Table', icon: LucideIcons.ban, variant: QeVariant.secondary, fullWidth: true, onPressed: () => _pick(TableAction.block)),
      ];
    }
    if (_table.isJoinedSitting) {
      return [
        Text('One group sits at ${_table.sittingGroupNames}. They leave together, so all ${_table.joinedTables.length + 1} tables are freed.',
            style: AppTheme.sans(13, color: AppTheme.body).copyWith(height: 1.5)),
        const SizedBox(height: 12),
        QeButton(
          label: 'Free ${_table.sittingGroupNames}',
          icon: LucideIcons.circleCheck,
          variant: QeVariant.secondary,
          fullWidth: true,
          onPressed: () => _pick(TableAction.free),
        ),
        const SizedBox(height: 10),
        _changeTableButton(),
      ];
    }
    if (_table.isOccupied) {
      return [
        QeButton(
          label: 'Free',
          icon: LucideIcons.circleCheck,
          variant: QeVariant.secondary,
          fullWidth: true,
          onPressed: () => _pick(TableAction.free),
        ),
        const SizedBox(height: 10),
        _changeTableButton(),
      ];
    }
    return [QeButton(label: 'Unblock Table', icon: LucideIcons.circleCheck, fullWidth: true, onPressed: () => _pick(TableAction.unblock))];
  }

  /// "Waiting for #9 Desai · called 3 min ago. Seat them when they sit down." The call time comes from the line.
  Widget _heldGuestNote() {
    final entries = ref.read(queueProvider).valueOrNull ?? const <QueueEntry>[];
    final guest = entries.where((e) => e.id == _table.heldForEntryId).firstOrNull;
    final calledAt = guest?.calledAt;
    final aiCall = guest?.aiCall;
    final since = (calledAt == null ? '' : ' · called ${_calledAgoLabel(calledAt)}') +
        (aiCall == null ? '' : ' · ${AiCallBadge.label(aiCall)}');
    final where = _table.isJoinedGroup ? ' at ${_table.sittingGroupNames}' : '';
    return Text('Waiting for ${_table.guestLabel}$where$since. Seat them when they sit down.',
        style: AppTheme.sans(13, color: AppTheme.body).copyWith(height: 1.5));
  }

  /// "just now" or "3 min ago".
  static String _calledAgoLabel(DateTime calledAt) {
    final minutes = DateTime.now().difference(calledAt).inMinutes;
    return minutes < 1 ? 'just now' : '${sittingTimeLabel(minutes)} ago';
  }

  /// Moves the guests here (with their joined tables) to other free tables.
  Widget _changeTableButton() => QeButton(
        label: 'Move',
        icon: LucideIcons.arrowRightLeft,
        variant: QeVariant.secondary,
        fullWidth: true,
        onPressed: () => _pick(TableAction.changeTable),
      );

  Widget _editRemoveRow() => Row(children: [
        Expanded(
          child: QeButton(
            label: 'Edit',
            icon: LucideIcons.pencil,
            variant: QeVariant.secondary,
            size: QeSize.md,
            fullWidth: true,
            onPressed: () => _pick(TableAction.edit),
          ),
        ),
        if (!_table.isOccupied && !_table.isHeld) ...[
          const SizedBox(width: 10),
          Expanded(
            child: QeButton(
              label: 'Remove',
              icon: LucideIcons.trash2,
              variant: QeVariant.destructive,
              size: QeSize.md,
              fullWidth: true,
              onPressed: () => _pick(TableAction.remove),
            ),
          ),
        ],
      ]);

  /// Whose turn the table is, with one big button and "Other guest".
  Widget _nextActionSection() => FutureBuilder<TableNextAction>(
        future: _nextAction,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Padding(
              padding: EdgeInsets.symmetric(vertical: 12),
              child: Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: AppTheme.brown))),
            );
          }
          final next = snapshot.data;
          if (snapshot.hasError || next == null || !next.hasGuest) {
            return Text(
              snapshot.hasError ? 'Could not load who is next.' : 'Nobody is waiting in line.',
              style: AppTheme.sans(13, color: AppTheme.muted),
            );
          }
          return TableTurnPanel(
            next: next,
            tableName: _table.name,
            tableIsFree: _table.isFree,
            onBigButton: () => _pick(
              next.isKeep ? TableAction.keepForGuest : TableAction.giveToGuest,
              guest: (queueEntryId: next.guest!.queueEntryId, label: guestLabel(next.guest!.queueNumber, next.guest!.customerName)),
              tableNames: next.tableNames,
            ),
            onGiveToOther: () => _pick(TableAction.giveToOtherGuest),
          );
        },
      );
}

/// "#2 Desai" or "#2" without a name.
String guestLabel(int queueNumber, String? name) => name == null || name.isEmpty ? '#$queueNumber' : '#$queueNumber $name';

/// The turn part of a table's card: the guest, the seats ready for a big group, one big button
/// (call, keep, or call to joined tables) and "Other guest".
class TableTurnPanel extends StatelessWidget {
  final TableNextAction next;
  final String tableName;
  /// False when guests still sit there: closing the card then leaves it occupied, not free.
  final bool tableIsFree;
  final VoidCallback onBigButton;
  final VoidCallback onGiveToOther;
  const TableTurnPanel({
    super.key,
    required this.next,
    required this.tableName,
    this.tableIsFree = true,
    required this.onBigButton,
    required this.onGiveToOther,
  });

  @override
  Widget build(BuildContext context) {
    final guest = next.guest!;
    final token = '#${guest.queueNumber}';
    final joined = next.isCallJoined;
    final accent = joined ? AppTheme.green : AppTheme.brown;
    final bigLabel = switch (next.action) {
      'keep' => 'Keep $tableName for $token · ${next.seatsReady}/${next.seatsNeeded}',
      'call_joined' => 'Call $token to ${next.tableNames}',
      _ => 'Call $token to $tableName',
    };
    final note = switch (next.action) {
      'keep' => _keepNote(token, guest),
      'call_joined' => ['${next.tableNames} joined together seat $token.', _passedNote()].where((t) => t.isNotEmpty).join(' '),
      _ => _passedNote(),
    };

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: joined ? AppTheme.greenBg : AppTheme.accentSoft,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: accent, width: 1.5),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(guestLabel(guest.queueNumber, guest.customerName),
                    maxLines: 1, overflow: TextOverflow.ellipsis, style: AppTheme.sans(17, weight: FontWeight.w800, color: AppTheme.ink)),
                Text('${guestCountLabel(guest.partySize)} · waited ${guest.waitedMinutes} min',
                    style: AppTheme.sans(12.5, weight: FontWeight.w600, color: AppTheme.body)),
              ]),
            ),
            if (guest.turnLocked) _TurnBadge(label: 'Turn locked', color: AppTheme.brown),
            if (!guest.turnLocked && next.isCall) _TurnBadge(label: 'Fits', color: AppTheme.green),
          ]),
          if (!next.isCall) ...[
            const SizedBox(height: 12),
            _SeatsBar(ready: next.seatsReady, needed: next.seatsNeeded, label: 'With ${next.tableNames}', color: accent),
          ],
        ]),
      ),
      const SizedBox(height: 12),
      QeButton(label: bigLabel, icon: next.isKeep ? LucideIcons.bookmark : LucideIcons.bellRing, fullWidth: true, onPressed: onBigButton),
      if (note.isNotEmpty) ...[
        const SizedBox(height: 8),
        Text(note, style: AppTheme.sans(12.5, color: AppTheme.body).copyWith(height: 1.45)),
      ],
      for (final hint in next.freeTableHints) ...[
        const SizedBox(height: 6),
        Text(
          '#${hint.queueNumber} (${hint.partySize}) fits ${hint.tableName}, which is free. Tap ${hint.tableName} to call them.',
          style: AppTheme.sans(12.5, weight: FontWeight.w600, color: AppTheme.green).copyWith(height: 1.45),
        ),
      ],
      const SizedBox(height: 8),
      QeButton(label: 'Other guest', variant: QeVariant.secondary, size: QeSize.md, fullWidth: true, onPressed: onGiveToOther),
    ]);
  }

  /// Why the table is offered for keeping, what keeping does, and that it is only a suggestion.
  String _keepNote(String token, TableTurnGuest guest) {
    final why = guest.turnLocked
        ? "$token's turn is locked: smaller groups went ahead of them $maxPassesBeforeLock times, so free tables are now saved for them."
        : 'Nobody in line fits $tableName alone. $token (${guest.partySize} guests) is first in line.';
    return '$why Keep it to start joining tables for them: a kept table is not offered to others, and $token is called '
        'once kept tables reach ${guest.partySize} seats. Not now? Close this card and ${tableIsFree ? '$tableName stays free' : 'nothing changes'}.';
  }

  /// "#2 (6) doesn't fit T2. Passed 1 of 2. ..." when a later guest gets the table; with several
  /// guests each one's passes are named, and only those who reach the limit are called locked.
  String _passedNote() {
    final passed = next.passedGuests;
    if (passed.isEmpty) return '';
    final names = passed.map((g) => '#${g.queueNumber} (${g.partySize})').join(', ');
    final verb = passed.length == 1 ? "doesn't" : "don't";
    final counts = passed.map((g) => g.passesAfterCall).toSet();
    final passes = counts.length == 1
        ? 'Passed ${counts.first} of $maxPassesBeforeLock.'
        : '${passed.map((g) => '#${g.queueNumber} passed ${g.passesAfterCall} of $maxPassesBeforeLock').join(', ')}.';
    final locked = [for (final g in passed) if (g.passesAfterCall >= maxPassesBeforeLock) '#${g.queueNumber}'];
    final after = locked.isEmpty
        ? 'After $maxPassesBeforeLock passes a turn is locked and free tables are saved for that group.'
        : '${locked.join(' and ')} ${locked.length == 1 ? 'is' : 'are'} now locked: the next free tables are saved for them until they fit.';
    return '$names $verb fit $tableName. $passes $after';
  }
}

/// Passes after which a big group's turn locks; the server rule (TableTurnRules::MAX_PASSES) decides.
const int maxPassesBeforeLock = 2;

class _TurnBadge extends StatelessWidget {
  final String label;
  final Color color;
  const _TurnBadge({required this.label, required this.color});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999)),
        child: Text(label, style: AppTheme.sans(11.5, weight: FontWeight.w800, color: color)),
      );
}

/// "With T3 + T1 · 4/6 seats" and a bar filling up.
class _SeatsBar extends StatelessWidget {
  final int ready;
  final int needed;
  final String label;
  final Color color;
  const _SeatsBar({required this.ready, required this.needed, required this.label, required this.color});

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(label, style: AppTheme.sans(12.5, weight: FontWeight.w800, color: AppTheme.ink))),
          Text('$ready/$needed seats', style: AppTheme.sans(12.5, weight: FontWeight.w800, color: color)),
        ]),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: LinearProgressIndicator(
            value: needed == 0 ? 1 : (ready / needed).clamp(0, 1).toDouble(),
            minHeight: 8,
            color: color,
            backgroundColor: Colors.white,
          ),
        ),
      ]);
}

/// Warning after a guest is restored as called but their table was taken meanwhile; null when all is well.
/// Only with Table management on: without it, called guests never have a table.
String? buildNoTableAfterRestoreWarning(QueueEntry entry, {required bool tableMode}) {
  if (!tableMode || !entry.isCalledWithoutTable) return null;
  final token = '#${entry.queueNumber}';
  return '$token is back, but their table is in use now. Undo Call for $token, then give them a free table.';
}
