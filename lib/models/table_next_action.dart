/// What tapping a table offers, worked out by the server with the one rule: the first guest in line
/// who fits gets the table, but a big group passed 2 times gets a locked turn and tables are kept for them.
class TableNextAction {
  /// 'call', 'keep', 'call_joined' or 'none' (nobody waiting).
  final String action;
  final TableTurnGuest? guest;
  /// The tables the guest is called to or kept with: kept tables first, then the tapped one.
  final List<({int id, String name, int seats})> tables;
  final int seatsReady;
  final int seatsNeeded;
  /// Guests ahead in line who do not fit, with the passes they will have after this call.
  final List<({int queueNumber, int partySize, int passesAfterCall})> passedGuests;
  /// Guests left for another free table that fits them alone, so this table goes to someone else.
  final List<({int queueNumber, int partySize, String tableName})> freeTableHints;

  const TableNextAction({
    required this.action,
    this.guest,
    this.tables = const [],
    this.seatsReady = 0,
    this.seatsNeeded = 0,
    this.passedGuests = const [],
    this.freeTableHints = const [],
  });

  bool get isCall => action == 'call';
  bool get isKeep => action == 'keep';
  bool get isCallJoined => action == 'call_joined';
  bool get hasGuest => guest != null && action != 'none';

  /// "T3 + T1".
  String get tableNames => tables.map((t) => t.name).join(' + ');

  factory TableNextAction.fromJson(Map<String, dynamic> json) => TableNextAction(
        action: json['action'] as String? ?? 'none',
        guest: json['guest'] is Map ? TableTurnGuest.fromJson(json['guest'] as Map<String, dynamic>) : null,
        tables: [
          for (final t in (json['tables'] as List? ?? const []).cast<Map<String, dynamic>>())
            (id: t['id'] as int, name: t['name'] as String? ?? '', seats: t['seats'] as int? ?? 0),
        ],
        seatsReady: json['seats_ready'] as int? ?? 0,
        seatsNeeded: json['seats_needed'] as int? ?? 0,
        passedGuests: [
          for (final g in (json['passed_guests'] as List? ?? const []).cast<Map<String, dynamic>>())
            (
              queueNumber: g['queue_number'] as int,
              partySize: g['party_size'] as int? ?? 1,
              passesAfterCall: g['passes_after_call'] as int? ?? 1,
            ),
        ],
        freeTableHints: [
          for (final h in (json['free_table_hints'] as List? ?? const []).cast<Map<String, dynamic>>())
            (queueNumber: h['queue_number'] as int, partySize: h['party_size'] as int? ?? 1, tableName: h['table_name'] as String? ?? ''),
        ],
      );
}

/// The guest a table's next action is for.
class TableTurnGuest {
  final int queueEntryId;
  final int queueNumber;
  final String? customerName;
  final int partySize;
  final int waitedMinutes;
  final int passedCount;
  final bool turnLocked;

  const TableTurnGuest({
    required this.queueEntryId,
    required this.queueNumber,
    this.customerName,
    required this.partySize,
    this.waitedMinutes = 0,
    this.passedCount = 0,
    this.turnLocked = false,
  });

  factory TableTurnGuest.fromJson(Map<String, dynamic> json) => TableTurnGuest(
        queueEntryId: json['queue_entry_id'] as int,
        queueNumber: json['queue_number'] as int,
        customerName: json['customer_name'] as String?,
        partySize: json['party_size'] as int? ?? 1,
        waitedMinutes: json['waited_minutes'] as int? ?? 0,
        passedCount: json['passed_count'] as int? ?? 0,
        turnLocked: json['turn_locked'] as bool? ?? false,
      );

  /// "Desai" or "Guest" without a name.
  String get name => customerName == null || customerName!.isEmpty ? 'Guest' : customerName!;
}
