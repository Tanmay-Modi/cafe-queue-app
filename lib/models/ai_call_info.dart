/// The AI "table ready" call of a called guest, as the server reports it in "ai_call".
class AiCallInfo {
  /// scheduled, calling, coming, left, not_picked, no_reply or not_called.
  final String state;
  /// When the call is due (state "scheduled" only).
  final DateTime? dueAt;
  /// Why no call was made (state "not_called" only): outside_hours, weekly_limit, do_not_call, no_table, line_problem.
  final String? reason;

  const AiCallInfo({required this.state, this.dueAt, this.reason});

  /// Null when the server sent no badge (AI calls off, or an older server).
  static AiCallInfo? fromJson(Object? json) {
    if (json is! Map<String, dynamic> || json['state'] is! String) return null;
    final dueAt = json['due_at'];
    return AiCallInfo(
      state: json['state'] as String,
      dueAt: dueAt is String ? DateTime.tryParse(dueAt)?.toLocal() : null,
      reason: json['reason'] as String?,
    );
  }

  /// Compared by the list's redraw check.
  String get signature => '$state|${dueAt?.toIso8601String() ?? ''}|${reason ?? ''}';
}
