import 'package:flutter/foundation.dart' show listEquals;

import 'ai_call_info.dart';

class QueueEntry {
  final int id;
  final int queueNumber;
  final String? customerName;
  final String displayName;
  final String phone;
  final int partySize;
  final String status;
  final String source;
  /// Place among waiting guests; 1 gets the big Call button.
  final int position;
  final int? estimatedWaitMinutes;
  /// Groups still to be seated before this guest, as the customer's page shows (null once called).
  final int? groupsAhead;
  /// Smart ETA range in minutes (null once called or on an older server).
  final int? etaLow;
  final int? etaHigh;
  /// True when no table has freed for much longer than usual.
  final bool etaSlower;
  /// True while the guest is in line, so party size, name and phone can be corrected.
  final bool canEdit;
  /// True while a call made by mistake can still be undone.
  final bool canUndoCall;
  /// True when a cancelled, skipped or no-show guest can be restored today.
  final bool canRestore;
  final DateTime? calledAt;
  final DateTime? seatedAt;
  final DateTime? cancelledAt;
  final DateTime? noShowAt;
  final DateTime createdAt;
  /// Tables the guest was called to or sits at; empty when none (or an older server).
  final List<String> tableNames;
  /// Times later guests were called before this waiting guest (today's list only).
  final int passedCount;
  /// True for the waiting big group whose turn is locked: free tables are kept for them.
  final bool turnLocked;
  /// The AI "table ready" call: due, calling, coming, left, no answer... Null when there is none.
  final AiCallInfo? aiCall;

  const QueueEntry({
    required this.id,
    required this.queueNumber,
    this.customerName,
    required this.displayName,
    required this.phone,
    required this.partySize,
    required this.status,
    required this.source,
    required this.position,
    this.estimatedWaitMinutes,
    this.groupsAhead,
    this.etaLow,
    this.etaHigh,
    this.etaSlower = false,
    this.canEdit = false,
    this.canUndoCall = false,
    this.canRestore = false,
    this.calledAt,
    this.seatedAt,
    this.cancelledAt,
    this.noShowAt,
    required this.createdAt,
    this.tableNames = const [],
    this.passedCount = 0,
    this.turnLocked = false,
    this.aiCall,
  });

  factory QueueEntry.fromJson(Map<String, dynamic> json) => QueueEntry(
    id:                    json['id'] as int,
    queueNumber:           json['queue_number'] as int,
    customerName:          json['customer_name'] as String?,
    displayName:           json['display_name'] as String? ?? json['customer_name'] as String? ?? json['phone'] as String? ?? '',
    phone:                 json['phone'] as String? ?? '',
    partySize:             json['party_size'] as int? ?? 1,
    status:                json['status'] as String? ?? '',
    source:                json['source'] as String? ?? '',
    position:              json['position'] as int? ?? 0,
    estimatedWaitMinutes:  json['estimated_wait_minutes'] as int?,
    groupsAhead:           json['groups_ahead'] as int?,
    etaLow:                json['eta_low'] as int?,
    etaHigh:               json['eta_high'] as int?,
    etaSlower:             json['eta_slower'] as bool? ?? false,
    canEdit:               json['can_edit'] as bool? ?? false,
    canUndoCall:           json['can_undo_call'] as bool? ?? false,
    canRestore:            json['can_restore'] as bool? ?? false,
    calledAt:              json['called_at'] != null ? DateTime.parse(json['called_at'] as String).toLocal() : null,
    seatedAt:              json['seated_at'] != null ? DateTime.parse(json['seated_at'] as String).toLocal() : null,
    cancelledAt:           json['cancelled_at'] != null ? DateTime.parse(json['cancelled_at'] as String).toLocal() : null,
    noShowAt:              json['no_show_at'] != null ? DateTime.parse(json['no_show_at'] as String).toLocal() : null,
    createdAt:             json['created_at'] != null ? DateTime.parse(json['created_at'] as String).toLocal() : DateTime.now(),
    tableNames:            [for (final name in json['table_names'] as List? ?? const []) name as String],
    passedCount:           json['passed_count'] as int? ?? 0,
    turnLocked:            json['turn_locked'] as bool? ?? false,
    aiCall:                AiCallInfo.fromJson(json['ai_call']),
  );

  bool get isActive => ['waiting', 'next', 'called'].contains(status);

  /// Called, but no table is held for them (with Table management: their table was taken meanwhile).
  bool get isCalledWithoutTable => status == 'called' && tableNames.isEmpty;

  List<Object?> get _fields => [
        id, queueNumber, customerName, displayName, phone, partySize, status, source,
        position, estimatedWaitMinutes, groupsAhead, etaLow, etaHigh, etaSlower, canEdit, canUndoCall,
        canRestore, calledAt, seatedAt, cancelledAt, noShowAt, createdAt, tableNames.join(','), passedCount, turnLocked,
        aiCall?.signature,
      ];

  /// Same values as another entry, so a background refresh that changed nothing skips the redraw.
  @override
  bool operator ==(Object other) =>
      identical(this, other) || other is QueueEntry && listEquals(_fields, other._fields);

  @override
  int get hashCode => Object.hashAll(_fields);
}
