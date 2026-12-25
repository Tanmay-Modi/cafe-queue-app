class CafeSettings {
  final int averageMinutesPerParty;
  final bool smsEnabled;
  final String notificationChannel;

  /// The server can reach guests by SMS for every queue update (set up by an admin, templates approved);
  /// only then the owner may pick SMS or Both.
  final bool smsAvailable;
  final bool queueEnabled;

  /// On: Tables tab, and a free table tells the owner who is next. Off: queue only.
  final bool tableModeEnabled;

  /// An admin made AI calls available to this cafe; only then the owner sees the switch.
  final bool aiCallAvailable;

  /// The owner's switch: an AI phones a called guest who does not come.
  final bool aiCallEnabled;
  final Map<String, dynamic> support;

  const CafeSettings({
    required this.averageMinutesPerParty,
    required this.smsEnabled,
    required this.notificationChannel,
    required this.queueEnabled,
    this.smsAvailable = false,
    this.tableModeEnabled = false,
    this.aiCallAvailable = false,
    this.aiCallEnabled = true,
    this.support = const {},
  });

  factory CafeSettings.fromJson(Map<String, dynamic> json) => CafeSettings(
    averageMinutesPerParty: json['average_minutes_per_party'] as int? ?? 10,
    smsEnabled:             json['sms_enabled'] as bool? ?? true,
    notificationChannel:    json['notification_channel'] as String? ?? 'whatsapp',
    smsAvailable:           json['sms_available'] as bool? ?? false,
    queueEnabled:           json['queue_enabled'] as bool? ?? true,
    tableModeEnabled:       json['table_mode_enabled'] as bool? ?? false,
    aiCallAvailable:        json['ai_call_available'] as bool? ?? false,
    aiCallEnabled:          json['ai_call_enabled'] as bool? ?? true,
    support:                (json['support'] as Map?)?.cast<String, dynamic>() ?? const {},
  );
}
