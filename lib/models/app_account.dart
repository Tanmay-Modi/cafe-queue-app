/// Who is signed in to the cafe app: the owner, or a staff member with the jobs the owner gave.
/// The server checks every request too; this only decides which tabs and buttons show.
class AppAccount {
  final bool isOwner;
  final String name;
  final bool canManageQueue;
  final bool canManageTables;

  const AppAccount({required this.isOwner, required this.name, required this.canManageQueue, required this.canManageTables});

  /// Whether this phone registers for pushes: the owner (admin news, free tables) and staff who
  /// call guests ("T2 is free"). A table-only staff phone gets none.
  bool get getsPushAlerts => isOwner || canManageQueue;

  /// Sessions saved before staff accounts existed are always the owner's.
  static const owner = AppAccount(isOwner: true, name: '', canManageQueue: true, canManageTables: true);

  /// Reads the `account` block of the sign-in or profile answer; missing means the owner.
  factory AppAccount.fromJson(Map<String, dynamic>? json) {
    if (json == null || json['type'] != 'staff') {
      return AppAccount(isOwner: true, name: (json?['name'] as String?) ?? '', canManageQueue: true, canManageTables: true);
    }
    return AppAccount(
      isOwner: false,
      name: (json['name'] as String?) ?? '',
      canManageQueue: json['can_manage_queue'] == true,
      canManageTables: json['can_manage_tables'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'type': isOwner ? 'owner' : 'staff',
        'name': name,
        'can_manage_queue': canManageQueue,
        'can_manage_tables': canManageTables,
      };

  /// The first page after sign-in: the owner's dashboard, the queue for a queue manager, else the tables.
  String get homeRoute => isOwner ? '/dashboard' : (canManageQueue ? '/queue' : '/tables');

  /// The staff job shown on the profile, e.g. "Queue manager · Table manager".
  String get jobLabel => isOwner
      ? 'Owner'
      : [if (canManageQueue) 'Queue manager', if (canManageTables) 'Table manager'].join(' · ');

  /// True when this person may open the page at [path]; others are sent to [homeRoute].
  bool allowsPage(String path) {
    if (isOwner) return true;
    if (path == '/profile' || path == '/tables') return true;
    // A table manager may look at a guest's details, but not the queue list or its tools.
    if (RegExp(r'^/queue/\d+$').hasMatch(path)) return true;
    if (!canManageQueue) return false;
    return path == '/queue' || path == '/queue/add' || path == '/queue/history' || path == '/qr-code' || path == '/notifications';
  }

  @override
  bool operator ==(Object other) =>
      other is AppAccount &&
      other.isOwner == isOwner &&
      other.name == name &&
      other.canManageQueue == canManageQueue &&
      other.canManageTables == canManageTables;

  @override
  int get hashCode => Object.hash(isOwner, name, canManageQueue, canManageTables);
}
