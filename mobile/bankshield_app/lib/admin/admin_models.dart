class AdminStats {
  final int totalUsers;
  final int totalAccounts;
  final int totalTransactions;
  final double totalVolume;
  final int blockedTransactions;
  final int criticalEvents;

  const AdminStats({
    required this.totalUsers,
    required this.totalAccounts,
    required this.totalTransactions,
    required this.totalVolume,
    required this.blockedTransactions,
    required this.criticalEvents,
  });

  factory AdminStats.fromJson(Map<String, dynamic> j) => AdminStats(
        totalUsers: j['total_users'] as int,
        totalAccounts: j['total_accounts'] as int,
        totalTransactions: j['total_transactions'] as int,
        totalVolume: double.parse(j['total_volume'].toString()),
        blockedTransactions: j['blocked_transactions'] as int,
        criticalEvents: j['critical_events'] as int,
      );
}

class AdminUser {
  final int id;
  final String fullName;
  final String email;
  final String role;

  const AdminUser({
    required this.id,
    required this.fullName,
    required this.email,
    required this.role,
  });

  factory AdminUser.fromJson(Map<String, dynamic> j) => AdminUser(
        id: j['id'] as int,
        fullName: j['full_name'] as String,
        email: j['email'] as String,
        role: j['role'] as String,
      );
}

class AdminTransaction {
  final int id;
  final int senderAccountId;
  final int receiverAccountId;
  final double amount;
  final String status; // PENDING, COMPLETED, BLOCKED
  final DateTime createdAt;

  const AdminTransaction({
    required this.id,
    required this.senderAccountId,
    required this.receiverAccountId,
    required this.amount,
    required this.status,
    required this.createdAt,
  });

  factory AdminTransaction.fromJson(Map<String, dynamic> j) =>
      AdminTransaction(
        id: j['id'] as int,
        senderAccountId: j['sender_account_id'] as int,
        receiverAccountId: j['receiver_account_id'] as int,
        amount: double.parse(j['amount'].toString()),
        status: j['status'] as String,
        createdAt: DateTime.parse(j['created_at'] as String),
      );
}

class SecurityEventItem {
  final int id;
  final String eventType;
  final String severity; // LOW, MEDIUM, HIGH, CRITICAL
  final String description;
  final DateTime createdAt;

  const SecurityEventItem({
    required this.id,
    required this.eventType,
    required this.severity,
    required this.description,
    required this.createdAt,
  });

  factory SecurityEventItem.fromJson(Map<String, dynamic> j) =>
      SecurityEventItem(
        id: j['id'] as int,
        eventType: j['event_type'] as String,
        severity: j['severity'] as String,
        description: j['description'] as String,
        createdAt: DateTime.parse(j['created_at'] as String),
      );
}
