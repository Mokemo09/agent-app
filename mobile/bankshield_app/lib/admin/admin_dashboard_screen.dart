import 'package:flutter/material.dart';

import '../main.dart' show navy, green, rawbankYellow, LoginScreen;
import 'admin_models.dart';
import 'admin_repository.dart';

class AdminDashboardScreen extends StatefulWidget {
  final AdminRepository repository;
  final String adminName;
  final String adminEmail;

  AdminDashboardScreen({super.key, AdminRepository? repository,
      this.adminName = 'Administrateur', this.adminEmail = ''})
      : repository = repository ?? MockAdminRepository();

  @override
  State<AdminDashboardScreen> createState() => _AdminDashboardScreenState();
}

class _AdminDashboardScreenState extends State<AdminDashboardScreen> {
  late Future<_AdminData> _future;

  @override
  void initState() {
    super.initState();
    _future = _load();
  }

  Future<_AdminData> _load() async {
    final r = widget.repository;
    final results = await Future.wait([
      r.fetchStats(),
      r.fetchUsers(),
      r.fetchTransactions(),
      r.fetchSecurityEvents(),
    ]);
    return _AdminData(
      stats: results[0] as AdminStats,
      users: results[1] as List<AdminUser>,
      transactions: results[2] as List<AdminTransaction>,
      events: results[3] as List<SecurityEventItem>,
    );
  }

  Future<void> _refresh() async {
    setState(() {
      _future = _load();
    });
    await _future;
  }

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 4,
      child: Scaffold(
        appBar: AppBar(
          backgroundColor: navy,
          foregroundColor: Colors.white,
          title: const Text('RAWBANKSHIELD IA'),
          actions: [
            IconButton(
              tooltip: 'Actualiser',
              icon: const Icon(Icons.refresh),
              onPressed: _refresh,
            ),
            PopupMenuButton<String>(
              tooltip: 'Compte administrateur',
              icon: const CircleAvatar(
                radius: 16,
                backgroundColor: rawbankYellow,
                foregroundColor: navy,
                child: Icon(Icons.person_outline, size: 20),
              ),
              onSelected: (value) {
                if (value == 'logout') {
                  Navigator.of(context).pushAndRemoveUntil(
                    MaterialPageRoute(builder: (_) => LoginScreen(initialEmail: widget.adminEmail)),
                    (_) => false,
                  );
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem<String>(
                  enabled: false,
                  child: SizedBox(
                    width: 220,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.adminName, style: const TextStyle(fontWeight: FontWeight.w700)),
                        if (widget.adminEmail.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(widget.adminEmail, style: Theme.of(context).textTheme.bodySmall),
                        ],
                        const SizedBox(height: 4),
                        const Text('Administrateur', style: TextStyle(color: Colors.black54, fontSize: 12)),
                      ],
                    ),
                  ),
                ),
                const PopupMenuDivider(),
                const PopupMenuItem<String>(
                  value: 'logout',
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.logout, color: Colors.redAccent),
                    title: Text('Se déconnecter'),
                  ),
                ),
              ],
            ),
            const SizedBox(width: 8),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white60,
            indicatorColor: rawbankYellow,
            tabs: [
              Tab(icon: Icon(Icons.dashboard_outlined), text: 'Vue d\'ensemble'),
              Tab(icon: Icon(Icons.people_outline), text: 'Utilisateurs'),
              Tab(icon: Icon(Icons.swap_horiz), text: 'Transactions'),
              Tab(icon: Icon(Icons.security), text: 'Sécurité'),
            ],
          ),
        ),
        body: FutureBuilder<_AdminData>(
          future: _future,
          builder: (context, snap) {
            if (snap.connectionState != ConnectionState.done) {
              return const Center(child: CircularProgressIndicator());
            }
            if (snap.hasError) {
              return _ErrorView(
                message: snap.error.toString().replaceFirst('Exception: ', ''),
                onRetry: _refresh,
              );
            }
            final d = snap.data!;
            return TabBarView(
              children: [
                _OverviewTab(data: d, onRefresh: _refresh),
                _UsersTab(users: d.users, onRefresh: _refresh),
                _TransactionsTab(items: d.transactions, onRefresh: _refresh),
                _SecurityTab(events: d.events, onRefresh: _refresh),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _AdminData {
  final AdminStats stats;
  final List<AdminUser> users;
  final List<AdminTransaction> transactions;
  final List<SecurityEventItem> events;

  _AdminData({
    required this.stats,
    required this.users,
    required this.transactions,
    required this.events,
  });
}

// ---------- Helpers ----------

Color severityColor(String s) {
  switch (s) {
    case 'CRITICAL':
      return const Color(0xFFB91C1C);
    case 'HIGH':
      return const Color(0xFFEA580C);
    case 'MEDIUM':
      return const Color(0xFFCA8A04);
    default:
      return green;
  }
}

Color statusColor(String s) {
  switch (s) {
    case 'COMPLETED':
      return green;
    case 'BLOCKED':
      return const Color(0xFFB91C1C);
    default:
      return const Color(0xFFCA8A04);
  }
}

String statusLabel(String s) {
  switch (s) {
    case 'COMPLETED':
      return 'Validée';
    case 'BLOCKED':
      return 'Bloquée';
    default:
      return 'En attente';
  }
}

String formatDate(DateTime d) {
  final l = d.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  return '${two(l.day)}/${two(l.month)}/${l.year} ${two(l.hour)}:${two(l.minute)}';
}

String formatMoney(double v) {
  final parts = v.toStringAsFixed(2).split('.');
  final intPart = parts[0].replaceAllMapped(
    RegExp(r'\B(?=(\d{3})+(?!\d))'),
    (_) => ' ',
  );
  return '$intPart,${parts[1]} \$';
}

class _Pill extends StatelessWidget {
  final String text;
  final Color color;

  const _Pill(this.text, this.color);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(31),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(
        text,
        style: TextStyle(color: color, fontSize: 12, fontWeight: FontWeight.bold),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorView({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.error_outline, size: 48, color: Color(0xFFB91C1C)),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            ElevatedButton(onPressed: onRetry, child: const Text('Réessayer')),
          ],
        ),
      ),
    );
  }
}

// ---------- Onglet 1 : vue d'ensemble ----------

class _OverviewTab extends StatelessWidget {
  final _AdminData data;
  final Future<void> Function() onRefresh;

  const _OverviewTab({required this.data, required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    final s = data.stats;
    final recent = data.events.take(3).toList();

    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          GridView.count(
            crossAxisCount: 2,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 12,
            crossAxisSpacing: 12,
            childAspectRatio: 1.5,
            children: [
              _StatCard(icon: Icons.people_outline, label: 'Utilisateurs', value: '${s.totalUsers}', color: navy),
              _StatCard(icon: Icons.account_balance_wallet_outlined, label: 'Comptes', value: '${s.totalAccounts}', color: navy),
              _StatCard(icon: Icons.swap_horiz, label: 'Transactions', value: '${s.totalTransactions}', color: rawbankYellow),
              _StatCard(icon: Icons.payments_outlined, label: 'Volume total', value: formatMoney(s.totalVolume), color: rawbankYellow),
              _StatCard(icon: Icons.block, label: 'Bloquées', value: '${s.blockedTransactions}', color: const Color(0xFFEA580C)),
              _StatCard(icon: Icons.warning_amber_rounded, label: 'Alertes critiques', value: '${s.criticalEvents}', color: const Color(0xFFB91C1C)),
            ],
          ),
          const SizedBox(height: 24),
          const Text(
            'Dernières alertes de sécurité',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: navy),
          ),
          const SizedBox(height: 8),
          if (recent.isEmpty)
            const Padding(
              padding: EdgeInsets.all(16),
              child: Text('Aucune alerte récente.'),
            )
          else
            ...recent.map((e) => _EventCard(event: e)),
        ],
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;

  const _StatCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 0,
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFE5E7EB)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Icon(icon, color: color),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                value,
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: color),
              ),
            ),
            Text(label, style: const TextStyle(color: Colors.grey)),
          ],
        ),
      ),
    );
  }
}

// ---------- Onglet 2 : utilisateurs ----------

class _UsersTab extends StatefulWidget {
  final List<AdminUser> users;
  final Future<void> Function() onRefresh;

  const _UsersTab({required this.users, required this.onRefresh});

  @override
  State<_UsersTab> createState() => _UsersTabState();
}

class _UsersTabState extends State<_UsersTab> {
  String query = '';

  @override
  Widget build(BuildContext context) {
    final q = query.toLowerCase();
    final filtered = widget.users
        .where((u) =>
            u.fullName.toLowerCase().contains(q) ||
            u.email.toLowerCase().contains(q))
        .toList();

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: TextField(
            onChanged: (v) => setState(() => query = v),
            decoration: const InputDecoration(
              hintText: 'Rechercher un utilisateur',
              prefixIcon: Icon(Icons.search),
            ),
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: widget.onRefresh,
            child: filtered.isEmpty
                ? ListView(children: const [
                    Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: Text('Aucun utilisateur trouvé.')),
                    ),
                  ])
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) {
                      final u = filtered[i];
                      final isAdmin = u.role == 'ADMIN';
                      return Card(
                        elevation: 0,
                        color: Colors.white,
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: isAdmin ? navy : green,
                            foregroundColor: Colors.white,
                            child: Text(u.fullName.isEmpty ? '?' : u.fullName[0].toUpperCase()),
                          ),
                          title: Text(u.fullName, style: const TextStyle(fontWeight: FontWeight.w600)),
                          subtitle: Text(u.email),
                          trailing: _Pill(u.role, isAdmin ? navy : green),
                        ),
                      );
                    },
                  ),
          ),
        ),
      ],
    );
  }
}

// ---------- Onglet 3 : transactions ----------

class _TransactionsTab extends StatelessWidget {
  final List<AdminTransaction> items;
  final Future<void> Function() onRefresh;

  const _TransactionsTab({required this.items, required this.onRefresh});

  @override
  Widget build(BuildContext context) {
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: items.isEmpty
          ? ListView(children: const [
              Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: Text('Aucune transaction.')),
              ),
            ])
          : ListView.separated(
              padding: const EdgeInsets.all(16),
              itemCount: items.length,
              separatorBuilder: (_, __) => const SizedBox(height: 8),
              itemBuilder: (_, i) {
                final t = items[i];
                return Card(
                  elevation: 0,
                  color: Colors.white,
                  child: ListTile(
                    title: Text(
                      formatMoney(t.amount),
                      style: const TextStyle(fontWeight: FontWeight.bold, color: navy),
                    ),
                    subtitle: Text(
                      'Compte #${t.senderAccountId} → #${t.receiverAccountId}\n${formatDate(t.createdAt)}',
                    ),
                    isThreeLine: true,
                    trailing: _Pill(statusLabel(t.status), statusColor(t.status)),
                  ),
                );
              },
            ),
    );
  }
}

// ---------- Onglet 4 : sécurité ----------

class _SecurityTab extends StatefulWidget {
  final List<SecurityEventItem> events;
  final Future<void> Function() onRefresh;

  const _SecurityTab({required this.events, required this.onRefresh});

  @override
  State<_SecurityTab> createState() => _SecurityTabState();
}

class _SecurityTabState extends State<_SecurityTab> {
  String? severity; // null = tous

  @override
  Widget build(BuildContext context) {
    final filtered = severity == null
        ? widget.events
        : widget.events.where((e) => e.severity == severity).toList();

    return Column(
      children: [
        SizedBox(
          height: 56,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            children: [
              for (final s in [null, 'CRITICAL', 'HIGH', 'MEDIUM', 'LOW'])
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text(s ?? 'Toutes'),
                    selected: severity == s,
                    onSelected: (_) => setState(() => severity = s),
                  ),
                ),
            ],
          ),
        ),
        Expanded(
          child: RefreshIndicator(
            onRefresh: widget.onRefresh,
            child: filtered.isEmpty
                ? ListView(children: const [
                    Padding(
                      padding: EdgeInsets.all(32),
                      child: Center(child: Text('Aucun événement.')),
                    ),
                  ])
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, i) => _EventCard(event: filtered[i]),
                  ),
          ),
        ),
      ],
    );
  }
}

class _EventCard extends StatelessWidget {
  final SecurityEventItem event;

  const _EventCard({required this.event});

  @override
  Widget build(BuildContext context) {
    final c = severityColor(event.severity);
    return Card(
      elevation: 0,
      color: Colors.white,
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: c.withAlpha(102)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.shield_outlined, color: c, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    event.eventType,
                    style: const TextStyle(fontWeight: FontWeight.bold, color: navy),
                  ),
                ),
                _Pill(event.severity, c),
              ],
            ),
            const SizedBox(height: 8),
            Text(event.description),
            const SizedBox(height: 6),
            Text(
              formatDate(event.createdAt),
              style: const TextStyle(color: Colors.grey, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}
