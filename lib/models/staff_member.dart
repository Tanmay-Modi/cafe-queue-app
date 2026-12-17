/// A person the owner lets into the cafe app, with their jobs.
class StaffMember {
  final int id;
  final String name;
  final String phone;
  final bool canManageQueue;
  final bool canManageTables;
  final DateTime? lastLoginAt;

  const StaffMember({
    required this.id,
    required this.name,
    required this.phone,
    required this.canManageQueue,
    required this.canManageTables,
    this.lastLoginAt,
  });

  factory StaffMember.fromJson(Map<String, dynamic> json) => StaffMember(
        id: json['id'] as int,
        name: json['name'] as String,
        phone: json['phone'] as String,
        canManageQueue: json['can_manage_queue'] == true,
        canManageTables: json['can_manage_tables'] == true,
        lastLoginAt: json['last_login_at'] == null ? null : DateTime.tryParse(json['last_login_at'] as String)?.toLocal(),
      );

  /// "Queue manager · Table manager".
  String get jobLabel => [if (canManageQueue) 'Queue manager', if (canManageTables) 'Table manager'].join(' · ');
}
