import 'package:flutter/foundation.dart' show listEquals;

/// One restaurant table on the Tables screen: free, held for a called guest, occupied by guests, or blocked.
class CafeTable {
  final int id;
  final String name;
  final int seats;
  /// 'free', 'held', 'occupied' or 'blocked'.
  final String status;
  /// Guests at the table, when staff entered it while seating.
  final int? partySize;
  final DateTime? seatedAt;
  /// Minutes the guests have sat, worked out by the server so a wrong phone clock does not matter.
  final int? occupiedMinutes;
  /// The called queue guest a held table is kept for (id and token).
  final int? heldForEntryId;
  final int? heldForQueueNumber;
  /// The waiting big group a free table is kept for, their size and the seats kept for them so far.
  final int? keptForEntryId;
  final int? keptForQueueNumber;
  final int? keptForPartySize;
  final int? keptSeatsReady;
  /// Other tables the same queue group sits at (joined tables); empty for one table or a walk-in.
  final List<String> joinedTables;
  /// The queue guest called to or sitting at the table (id, token and name); null for a walk-in.
  final int? guestEntryId;
  final int? guestQueueNumber;
  final String? guestName;

  const CafeTable({
    required this.id,
    required this.name,
    required this.seats,
    required this.status,
    this.partySize,
    this.seatedAt,
    this.occupiedMinutes,
    this.heldForEntryId,
    this.heldForQueueNumber,
    this.keptForEntryId,
    this.keptForQueueNumber,
    this.keptForPartySize,
    this.keptSeatsReady,
    this.joinedTables = const [],
    this.guestEntryId,
    this.guestQueueNumber,
    this.guestName,
  });

  bool get isFree => status == 'free';
  bool get isHeld => status == 'held';
  bool get isOccupied => status == 'occupied';
  bool get isBlocked => status == 'blocked';
  bool get isKept => isFree && keptForEntryId != null;
  /// Guests sit at this table joined with others, so freeing it frees all of them.
  bool get isJoinedSitting => isOccupied && joinedTables.isNotEmpty;
  /// A guest is called to this table joined with others, or sits there.
  bool get isJoinedGroup => (isOccupied || isHeld) && joinedTables.isNotEmpty;

  /// Who is at the table: "#9 Desai", "#9" without a name, or "Walk-in". A held table still knows
  /// its guest's token from held_for when an older server sends no guest.
  String get guestLabel {
    final number = guestQueueNumber ?? heldForQueueNumber;
    if (number == null) return 'Walk-in';
    final name = guestName?.trim() ?? '';
    return name.isEmpty ? '#$number' : '#$number $name';
  }

  /// This table and the tables joined with it, e.g. "T1 + T2 + T3".
  String get sittingGroupNames => [name, ...joinedTables].join(' + ');

  factory CafeTable.fromJson(Map<String, dynamic> json) {
    final heldFor = json['held_for'] is Map ? json['held_for'] as Map<String, dynamic> : null;
    final keptFor = json['kept_for'] is Map ? json['kept_for'] as Map<String, dynamic> : null;
    final guest = json['guest'] is Map ? json['guest'] as Map<String, dynamic> : null;
    return CafeTable(
        id: json['id'] as int,
        name: json['name'] as String? ?? '',
        seats: json['seats'] as int? ?? 1,
        status: json['status'] as String? ?? 'free',
        partySize: json['party_size'] as int?,
        seatedAt: json['seated_at'] != null ? DateTime.parse(json['seated_at'] as String).toLocal() : null,
        occupiedMinutes: json['occupied_minutes'] as int?,
        heldForEntryId: heldFor?['queue_entry_id'] as int?,
        heldForQueueNumber: heldFor?['queue_number'] as int?,
        keptForEntryId: keptFor?['queue_entry_id'] as int?,
        keptForQueueNumber: keptFor?['queue_number'] as int?,
        keptForPartySize: keptFor?['party_size'] as int?,
        keptSeatsReady: keptFor?['seats_ready'] as int?,
        joinedTables: [for (final n in (json['joined_tables'] as List?) ?? const []) n as String],
        guestEntryId: guest?['queue_entry_id'] as int?,
        guestQueueNumber: guest?['queue_number'] as int?,
        guestName: guest?['customer_name'] as String?,
      );
  }

  @override
  bool operator ==(Object other) =>
      other is CafeTable &&
      other.id == id &&
      other.name == name &&
      other.seats == seats &&
      other.status == status &&
      other.partySize == partySize &&
      other.seatedAt == seatedAt &&
      other.occupiedMinutes == occupiedMinutes &&
      other.heldForEntryId == heldForEntryId &&
      other.heldForQueueNumber == heldForQueueNumber &&
      other.keptForEntryId == keptForEntryId &&
      other.keptForQueueNumber == keptForQueueNumber &&
      other.keptForPartySize == keptForPartySize &&
      other.keptSeatsReady == keptSeatsReady &&
      listEquals(other.joinedTables, joinedTables) &&
      other.guestEntryId == guestEntryId &&
      other.guestQueueNumber == guestQueueNumber &&
      other.guestName == guestName;

  @override
  int get hashCode => Object.hash(id, name, seats, status, partySize, seatedAt, occupiedMinutes, heldForEntryId,
      heldForQueueNumber, keptForEntryId, keptForQueueNumber, keptForPartySize, keptSeatsReady, Object.hashAll(joinedTables), guestEntryId, guestQueueNumber, guestName);
}
