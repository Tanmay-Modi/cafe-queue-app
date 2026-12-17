/// A waiting guest the server suggests for a table: the group fits, best fit and longest wait first.
class TableSuggestion {
  final int queueEntryId;
  final int queueNumber;
  final String? customerName;
  final int partySize;
  final int waitedMinutes;
  /// True when the guest has waited 30 minutes or more, which puts them first.
  final bool longWait;

  const TableSuggestion({
    required this.queueEntryId,
    required this.queueNumber,
    this.customerName,
    required this.partySize,
    required this.waitedMinutes,
    this.longWait = false,
  });

  factory TableSuggestion.fromJson(Map<String, dynamic> json) => TableSuggestion(
        queueEntryId: json['queue_entry_id'] as int,
        queueNumber: json['queue_number'] as int,
        customerName: json['customer_name'] as String?,
        partySize: json['party_size'] as int? ?? 1,
        waitedMinutes: json['waited_minutes'] as int? ?? 0,
        longWait: json['long_wait'] as bool? ?? false,
      );

  /// "#9 Sharma" or "#9" without a name.
  String get label => customerName == null || customerName!.isEmpty ? '#$queueNumber' : '#$queueNumber $customerName';
}
