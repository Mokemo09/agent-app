import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../main.dart' show navy, green, rawbankGradient, rawbankYellow;

Future<void> _disposeDialogControllers(List<TextEditingController> controllers) async {
  // showDialog completes when pop starts; let the reverse transition detach fields.
  await Future<void>.delayed(const Duration(milliseconds: 250));
  for (final controller in controllers) {
    controller.dispose();
  }
}

class AgentWorkspaceScreen extends StatefulWidget {
  final String? token;
  final String baseUrl;

  const AgentWorkspaceScreen({super.key, this.token, this.baseUrl = 'http://10.0.2.2:8000'});

  @override
  State<AgentWorkspaceScreen> createState() => _AgentWorkspaceScreenState();
}

class _AgentWorkspaceScreenState extends State<AgentWorkspaceScreen> {
  int tab = 0;
  final clients = <_Client>[
    _Client('Awa Diallo', 'awa.diallo@mail.com', 'BS-004821', 2840.50, 'Vérifié'),
    _Client('Jean Moreau', 'jean.moreau@mail.com', 'BS-003107', 12450.00, 'Vérifié'),
    _Client('Sara Benali', 'sara.benali@mail.com', 'BS-008293', 760.25, 'À vérifier'),
    _Client('Luc Martin', 'luc.martin@mail.com', 'BS-001456', 5320.80, 'Vérifié'),
  ];
  final operations = <_Operation>[
    _Operation('Virement sortant', 'Awa Diallo ····4821', -250, DateTime.now().subtract(const Duration(minutes: 12)), 'Terminé'),
    _Operation('Retrait au guichet', 'Jean Moreau ····3107', -120, DateTime.now().subtract(const Duration(hours: 1)), 'Terminé'),
    _Operation('Dépôt espèces', 'Sara Benali ····8293', 500, DateTime.now().subtract(const Duration(hours: 2)), 'À valider'),
    _Operation('Virement entrant', 'Luc Martin ····1456', 980, DateTime.now().subtract(const Duration(hours: 3)), 'Terminé'),
  ];
  final requests = <_Request>[
    _Request('Carte bloquée après trois essais', 'Awa Diallo', 'Urgent', Icons.credit_card),
    _Request('Mise à jour des coordonnées', 'Jean Moreau', 'En cours', Icons.person_outline),
    _Request('Question sur un virement', 'Sara Benali', 'Nouveau', Icons.swap_horiz),
  ];
  final supportTickets = <Map<String, dynamic>>[];
  final alerts = <String>[
    'Vérifier la pièce d’identité de Sara Benali',
    'Dépôt de 500,00 \$ en attente de validation',
    'Aucune alerte de sécurité critique',
  ];
  String search = '';
  int? serverClientCount;
  int? serverOperationCount;
  int? serverPendingCount;
  int? serverRequestCount;

  @override
  void initState() {
    super.initState();
    if (widget.token != null) _loadBackend();
  }

  Future<void> _loadBackend() async {
    try {
      final headers = {'Authorization': 'Bearer ${widget.token}'};
      Future<dynamic> get(String path) async {
        final response = await http.get(Uri.parse('${widget.baseUrl}$path'), headers: headers);
        final body = jsonDecode(utf8.decode(response.bodyBytes));
        if (response.statusCode != 200) throw Exception(body is Map ? body['detail'] : 'Erreur serveur');
        return body;
      }
      final results = await Future.wait([
        get('/agent/dashboard'), get('/agent/clients'),
        get('/agent/operations'), get('/agent/requests'), get('/agent/alerts'),
        get('/agent/support'),
      ]);
      if (!mounted) return;
      final dashboard = results[0] as Map<String, dynamic>;
      final remoteClients = (results[1] as List).cast<Map<String, dynamic>>();
      final remoteOperations = (results[2] as List).cast<Map<String, dynamic>>();
      final remoteRequests = (results[3] as List).cast<Map<String, dynamic>>();
      final remoteAlerts = (results[4] as List).cast<Map<String, dynamic>>();
      final remoteTickets = (results[5] as List).cast<Map<String, dynamic>>();
      setState(() {
        serverClientCount = dashboard['total_clients'] as int;
        serverOperationCount = dashboard['operations_today'] as int;
        serverPendingCount = dashboard['pending_operations'] as int;
        serverRequestCount = dashboard['open_requests'] as int;
        clients
          ..clear()
          ..addAll(remoteClients.map((c) {
            final account = c['account'] as Map<String, dynamic>?;
            return _Client(c['full_name'] as String, c['email'] as String,
              account?['account_number'] as String? ?? 'Sans compte',
              double.tryParse(account?['balance']?.toString() ?? '') ?? 0,
              'À vérifier', accountId: account?['id'] as int?);
          }));
        operations
          ..clear()
          ..addAll(remoteOperations.map((o) {
            final isTransfer = o['kind'] == 'TRANSFER';
            final amount = double.tryParse(o['amount'].toString()) ?? 0;
            return _Operation(isTransfer ? 'Virement' : (o['operation_type'] == 'DEPOSIT' ? 'Dépôt espèces' : 'Retrait au guichet'),
              isTransfer ? 'Compte #${o['sender_account_id']} → #${o['receiver_account_id']}' : 'Compte #${o['account_id']}',
              isTransfer || o['operation_type'] == 'WITHDRAWAL' ? -amount : amount,
              DateTime.tryParse(o['created_at'] as String? ?? '') ?? DateTime.now(),
              o['status'] as String? ?? 'PENDING',
              operationId: o['id'] as int?, isTransfer: isTransfer);
          }));
        requests
          ..clear()
          ..addAll(remoteRequests.map((r) => _Request(r['title'] as String,
            'Client #${r['client_id']}', r['status'] as String, Icons.support_agent)));
        alerts
          ..clear()
          ..addAll(remoteAlerts.map((a) => a['message'] as String));
        supportTickets
          ..clear()
          ..addAll(remoteTickets);
      });
    } catch (error) {
      if (mounted) toast('Données serveur indisponibles : ${error.toString().replaceFirst('Exception: ', '')}');
    }
  }

  Future<dynamic> _postBackend(String path, Map<String, dynamic> payload) async {
    final response = await http.post(
      Uri.parse('${widget.baseUrl}$path'),
      headers: {
        'Authorization': 'Bearer ${widget.token}',
        'Content-Type': 'application/json',
      },
      body: jsonEncode(payload),
    );
    final body = jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw Exception(body is Map ? body['detail'] : 'Erreur serveur');
    }
    return body;
  }

  Future<void> _reviewOperation(_Operation operation, String decision) async {
    if (widget.token == null || operation.operationId == null) return;
    try {
      final kind = operation.isTransfer ? 'transfers' : 'operations';
      final response = await http.post(
        Uri.parse('${widget.baseUrl}/agent/$kind/${operation.operationId}/review?decision=$decision'),
        headers: {'Authorization': 'Bearer ${widget.token}'},
      );
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(body is Map ? body['detail'] : 'Erreur serveur');
      }
      await _loadBackend();
      toast(decision == 'approve' ? 'Opération approuvée.' : 'Opération rejetée.');
    } catch (error) {
      toast(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  void toast(String message) => ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(message), behavior: SnackBarBehavior.floating),
      );

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: navy,
        foregroundColor: Colors.white,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('RAWBANKSHIELD IA', style: TextStyle(fontWeight: FontWeight.bold)),
          Text('Agence Centre · Connecté', style: TextStyle(fontSize: 12, color: Colors.white.withAlpha(190))),
        ]),
        actions: [
          IconButton(tooltip: 'Notifications', onPressed: () => _showAlerts(context), icon: const Icon(Icons.notifications_outlined)),
          IconButton(tooltip: 'Déconnexion', onPressed: () => Navigator.pop(context), icon: const Icon(Icons.logout)),
        ],
      ),
      body: SafeArea(child: IndexedStack(index: tab, children: [
        _home(), _clients(), _operations(), _requests(),
      ])),
      floatingActionButton: tab == 2
          ? FloatingActionButton.extended(onPressed: _newOperation, backgroundColor: rawbankYellow, foregroundColor: navy, icon: const Icon(Icons.add), label: const Text('Nouvelle opération'))
          : null,
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (v) => setState(() => tab = v),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.dashboard_outlined), selectedIcon: Icon(Icons.dashboard), label: 'Accueil'),
          NavigationDestination(icon: Icon(Icons.people_outline), selectedIcon: Icon(Icons.people), label: 'Clients'),
          NavigationDestination(icon: Icon(Icons.swap_horiz), selectedIcon: Icon(Icons.swap_horiz), label: 'Opérations'),
          NavigationDestination(icon: Icon(Icons.support_agent), selectedIcon: Icon(Icons.support_agent), label: 'Demandes'),
        ],
      ),
    );
  }

  Widget _home() => ListView(padding: const EdgeInsets.all(16), children: [
        Container(padding: const EdgeInsets.all(20), decoration: BoxDecoration(gradient: rawbankGradient, borderRadius: BorderRadius.circular(20)), child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Bonjour, Amadou 👋', style: TextStyle(color: navy, fontSize: 21, fontWeight: FontWeight.bold)),
          SizedBox(height: 6), Text('Voici le résumé de votre agence aujourd’hui.', style: TextStyle(color: Color(0xCC151515))),
        ])),
        const SizedBox(height: 16),
        GridView.count(shrinkWrap: true, physics: const NeverScrollableScrollPhysics(), crossAxisCount: 2, mainAxisSpacing: 10, crossAxisSpacing: 10, childAspectRatio: 1.5, children: [
          _metric('Clients suivis', '${serverClientCount ?? clients.length}', Icons.people_outline, navy),
          _metric('Opérations du jour', '${serverOperationCount ?? operations.length + 18}', Icons.swap_horiz, rawbankYellow),
          _metric('À traiter', '${serverPendingCount ?? requests.length}', Icons.pending_actions, const Color(0xFFB45309)),
          _metric('Volume du jour', '8 420,50 \$', Icons.account_balance_wallet_outlined, navy),
        ]),
        _section('Actions rapides'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          _quick('Nouveau client', Icons.person_add_alt_1, () => _newClient()),
          _quick('Virement', Icons.swap_horiz, _newOperation),
          _quick('Dépôt / retrait', Icons.payments_outlined, () => _newOperation(initial: 'Dépôt espèces')),
          _quick('Voir les alertes', Icons.shield_outlined, () => _showAlerts(context)),
        ]),
        _section('À suivre aujourd’hui'),
        ...alerts.take(2).map((a) => _row(Icons.info_outline, a, const Color(0xFFB45309))),
        _section('Dernières opérations'),
        ...operations.take(3).map(_operationTile),
      ]);

  Widget _clients() {
    final q = search.toLowerCase();
    final found = clients.where((c) => '${c.name} ${c.email} ${c.account}'.toLowerCase().contains(q)).toList();
    return Column(children: [
      Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 8), child: TextField(onChanged: (v) => setState(() => search = v), decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Nom, e-mail ou numéro de compte'))),
      Expanded(child: found.isEmpty ? const Center(child: Text('Aucun client trouvé.')) : ListView(padding: const EdgeInsets.all(12), children: [
        Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text('${found.length} clients', style: const TextStyle(fontWeight: FontWeight.bold, color: navy)), TextButton.icon(onPressed: _newClient, icon: const Icon(Icons.person_add_alt_1), label: const Text('Ajouter'))]),
        ...found.map((c) => Card(color: Colors.white, elevation: 0, child: ListTile(onTap: () => _clientDetails(c), leading: CircleAvatar(backgroundColor: navy, foregroundColor: Colors.white, child: Text(c.name[0])), title: Text(c.name, style: const TextStyle(fontWeight: FontWeight.w600)), subtitle: Text('${c.email}\nCompte ${c.account} · ${c.kyc}', maxLines: 2), isThreeLine: true, trailing: const Icon(Icons.chevron_right)))),
      ])),
    ]);
  }

  Widget _operations() => ListView(padding: const EdgeInsets.all(16), children: [
        Row(children: [Expanded(child: _metric('En attente', '${operations.where((o) => o.status == 'À valider').length}', Icons.hourglass_top, const Color(0xFFB45309))), const SizedBox(width: 10), Expanded(child: _metric('Aujourd’hui', '${operations.length + 18}', Icons.today, navy))]),
        const SizedBox(height: 14),
        const Text('Historique des opérations', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: navy)),
        const SizedBox(height: 8), ...operations.map(_operationTile),
        const SizedBox(height: 10), OutlinedButton.icon(onPressed: () => toast('Relevé de caisse préparé.'), icon: const Icon(Icons.receipt_long), label: const Text('Préparer le relevé de caisse')),
      ]);

  Widget _requests() => ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Suivi des demandes clients', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: navy)),
        const SizedBox(height: 6), const Text('Prenez en charge les demandes et suivez leur résolution.'),
        const SizedBox(height: 12),
        ...requests.map((r) => Card(color: Colors.white, elevation: 0, child: ListTile(leading: CircleAvatar(backgroundColor: rawbankYellow.withAlpha(35), child: Icon(r.icon, color: navy)), title: Text(r.title, style: const TextStyle(fontWeight: FontWeight.w600)), subtitle: Text('${r.client} · ${r.status}'), trailing: PopupMenuButton<String>(onSelected: (s) => setState(() => r.status = s), itemBuilder: (_) => const [PopupMenuItem(value: 'En cours', child: Text('Prendre en charge')), PopupMenuItem(value: 'Résolu', child: Text('Marquer comme résolu'))], child: const Icon(Icons.more_vert))))),
        _section('Messages de l’assistance'),
        if (supportTickets.isEmpty) const Text('Aucune demande client pour le moment.'),
        ...supportTickets.map((ticket) => Card(color: Colors.white, elevation: 0, child: ExpansionTile(
          leading: const Icon(Icons.support_agent, color: navy),
          title: Text(ticket['title'] as String? ?? 'Demande client'),
          subtitle: Text('${ticket['client_name']} · ${ticket['status']}'),
          children: [
            Padding(padding: const EdgeInsets.all(16), child: Align(alignment: Alignment.centerLeft, child: Text(ticket['message'] as String? ?? ''))),
            Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: Wrap(spacing: 8, children: [
              TextButton(onPressed: () => _updateSupportTicket(ticket, 'IN_PROGRESS'), child: const Text('Prendre en charge')),
              TextButton(onPressed: () => _updateSupportTicket(ticket, 'RESOLVED'), child: const Text('Clôturer')),
            ])),
          ],
        ))),
        const SizedBox(height: 8), FilledButton.icon(onPressed: _newRequest, icon: const Icon(Icons.add), label: const Text('Créer une demande')),
      ]);

  Future<void> _updateSupportTicket(Map<String, dynamic> ticket, String status) async {
    if (widget.token == null) return;
    try {
      final response = await http.patch(
        Uri.parse('${widget.baseUrl}/agent/support/${ticket['id']}'),
        headers: {'Authorization': 'Bearer ${widget.token}', 'Content-Type': 'application/json'},
        body: jsonEncode({'status': status}),
      );
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw Exception(body is Map ? body['detail'] : 'Erreur serveur');
      }
      await _loadBackend();
      toast(status == 'RESOLVED' ? 'Demande clôturée.' : 'Demande prise en charge.');
    } catch (error) {
      toast(error.toString().replaceFirst('Exception: ', ''));
    }
  }

  Widget _metric(String title, String value, IconData icon, Color color) => Card(elevation: 0, color: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Color(0xFFE5E7EB))), child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Icon(icon, color: color), Text(value, style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold, color: color)), Text(title, style: const TextStyle(color: Colors.black54, fontSize: 12))])));
  Widget _section(String title) => Padding(padding: const EdgeInsets.fromLTRB(0, 22, 0, 10), child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: navy)));
  Widget _quick(String label, IconData icon, VoidCallback action) => ActionChip(avatar: Icon(icon, color: navy, size: 19), label: Text(label), onPressed: action);
  Widget _row(IconData icon, String text, Color color) => Card(color: Colors.white, elevation: 0, child: ListTile(dense: true, leading: Icon(icon, color: color), title: Text(text)));
  Widget _operationTile(_Operation o) => Card(
        color: Colors.white,
        elevation: 0,
        child: ListTile(
          leading: CircleAvatar(
            backgroundColor: (o.amount >= 0 ? green : navy).withAlpha(24),
            child: Icon(o.amount >= 0 ? Icons.south_west : Icons.north_east,
                color: o.amount >= 0 ? green : navy),
          ),
          title: Text(o.label, style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Text('${o.client} · ${_time(o.date)}'),
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('${o.amount >= 0 ? '+' : ''}${o.amount.toStringAsFixed(2)} \$', style: TextStyle(fontWeight: FontWeight.bold, color: o.amount >= 0 ? green : navy)),
              Text(o.status, style: TextStyle(fontSize: 11, color: o.status == 'PENDING' || o.status == 'À valider' ? const Color(0xFF9A6B00) : Colors.grey)),
            ]),
            if (o.operationId != null && o.status == 'PENDING')
              PopupMenuButton<String>(
                tooltip: 'Valider ou rejeter',
                onSelected: (decision) => _reviewOperation(o, decision),
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'approve', child: Text('Approuver')),
                  PopupMenuItem(value: 'reject', child: Text('Rejeter')),
                ],
              ),
          ]),
        ),
      );
  String _time(DateTime d) => '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')} · ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

  void _showAlerts(BuildContext context) => showModalBottomSheet<void>(context: context, showDragHandle: true, builder: (_) => SafeArea(child: ListView(padding: const EdgeInsets.all(20), shrinkWrap: true, children: [const Text('Alertes et tâches', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: navy)), const SizedBox(height: 10), ...alerts.map((a) => ListTile(leading: const Icon(Icons.notifications_active_outlined, color: rawbankYellow), title: Text(a))), const ListTile(leading: Icon(Icons.shield_outlined, color: rawbankYellow), title: Text('Contrôles de sécurité actifs'), subtitle: Text('Vérification d’identité · détection des opérations inhabituelles'))])));

  void _clientDetails(_Client c) => showModalBottomSheet<void>(context: context, showDragHandle: true, isScrollControlled: true, builder: (ctx) => SafeArea(child: Padding(padding: const EdgeInsets.all(22), child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [Text(c.name, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: navy)), const SizedBox(height: 4), Text(c.email), const SizedBox(height: 18), _row(Icons.credit_card, 'Compte ${c.account}', navy), _row(Icons.account_balance_wallet_outlined, 'Solde ${c.balance.toStringAsFixed(2)} \$', green), _row(Icons.verified_user_outlined, 'Vérification : ${c.kyc}', c.kyc == 'Vérifié' ? green : const Color(0xFFB45309)), const SizedBox(height: 10), Wrap(spacing: 8, children: [FilledButton.icon(onPressed: () { Navigator.pop(ctx); _newOperation(client: c); }, icon: const Icon(Icons.swap_horiz), label: const Text('Opération')), OutlinedButton.icon(onPressed: () { Navigator.pop(ctx); _newRequest(client: c); }, icon: const Icon(Icons.support_agent), label: const Text('Demande'))])]))));

  Future<void> _newOperation({String? initial, _Client? client}) async {
    String type = initial ?? 'Virement sortant';
    final sourceClient = client ?? (clients.isEmpty ? null : clients.first);
    final form = GlobalKey<FormState>(); final amount = TextEditingController();
    final recipient = TextEditingController(text: type == 'Virement sortant' ? '' : client?.name ?? '');
    final ok = await showDialog<bool>(context: context, builder: (ctx) => StatefulBuilder(builder: (ctx, refresh) => AlertDialog(title: const Text('Nouvelle opération'), content: Form(key: form, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [DropdownButtonFormField<String>(initialValue: type, decoration: const InputDecoration(labelText: 'Type d’opération'), items: const ['Virement sortant', 'Dépôt espèces', 'Retrait au guichet'].map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(), onChanged: (v) => refresh(() => type = v!)), const SizedBox(height: 12), TextFormField(controller: recipient, decoration: const InputDecoration(labelText: 'Client / bénéficiaire'), validator: (v) => v == null || v.trim().isEmpty ? 'Ce champ est obligatoire.' : null), const SizedBox(height: 12), TextFormField(controller: amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Montant', suffixText: '\$'), validator: (v) => double.tryParse((v ?? '').replaceAll(',', '.')) == null || double.parse((v ?? '0').replaceAll(',', '.')) <= 0 ? 'Saisissez un montant valide.' : null)]))), actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')), FilledButton(onPressed: () { if (form.currentState!.validate()) Navigator.pop(ctx, true); }, child: const Text('Enregistrer'))])));
    if (ok == true && mounted) {
      final val = double.parse(amount.text.replaceAll(',', '.'));
      if (widget.token != null) {
        try {
          final source = sourceClient;
          if (source == null || source.accountId == null) {
            throw Exception('Aucun compte source disponible.');
          }
          if (type == 'Virement sortant') {
            final beneficiary = clients.firstWhere(
              (c) => c.accountId != source.accountId &&
                  '${c.name} ${c.email} ${c.account}'.toLowerCase().contains(recipient.text.trim().toLowerCase()),
              orElse: () => source,
            );
            if (beneficiary.accountId == null || beneficiary.accountId == source.accountId) {
              throw Exception('Bénéficiaire introuvable. Saisissez son nom, e-mail ou numéro de compte.');
            }
            await _postBackend('/agent/transfers', {
              'sender_account_id': source.accountId,
              'receiver_account_id': beneficiary.accountId,
              'amount': val,
            });
          } else {
            final kind = type == 'Dépôt espèces' ? 'DEPOSIT' : 'WITHDRAWAL';
            await _postBackend('/agent/operations', {
              'account_id': source.accountId,
              'operation_type': kind,
              'amount': val,
            });
          }
          await _loadBackend();
          toast('Opération enregistrée sur le serveur et mise en attente de validation.');
        } catch (error) {
          toast(error.toString().replaceFirst('Exception: ', ''));
        }
      } else {
        setState(() { operations.insert(0, _Operation(type, recipient.text.trim(), type == 'Dépôt espèces' ? val : -val, DateTime.now(), 'À valider')); });
        toast('Opération enregistrée et mise en attente de validation.');
      }
    }
    await _disposeDialogControllers([amount, recipient]);
  }

  Future<void> _newClient() async {
    final form = GlobalKey<FormState>(); final name = TextEditingController(); final email = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(title: const Text('Ajouter un client'), content: Form(key: form, child: Column(mainAxisSize: MainAxisSize.min, children: [TextFormField(controller: name, decoration: const InputDecoration(labelText: 'Nom complet'), validator: (v) => v == null || v.trim().isEmpty ? 'Nom obligatoire' : null), const SizedBox(height: 10), TextFormField(controller: email, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Adresse e-mail'), validator: (v) => v == null || !v.contains('@') ? 'E-mail invalide' : null)])), actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')), FilledButton(onPressed: () { if (form.currentState!.validate()) Navigator.pop(ctx, true); }, child: const Text('Créer'))]));
    if (ok == true && mounted) { setState(() => clients.add(_Client(name.text.trim(), email.text.trim(), 'BS-${(1000 + clients.length * 137).toString()}', 0, 'À vérifier'))); toast('Fiche client créée. Vérification d’identité à effectuer.'); }
    await _disposeDialogControllers([name, email]);
  }

  Future<void> _newRequest({_Client? client}) async {
    final title = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(title: const Text('Nouvelle demande'), content: TextField(controller: title, decoration: const InputDecoration(labelText: 'Sujet de la demande')), actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')), FilledButton(onPressed: () { if (title.text.trim().isNotEmpty) Navigator.pop(ctx, true); }, child: const Text('Créer'))]));
    if (ok == true && mounted) { setState(() => requests.insert(0, _Request(title.text.trim(), client?.name ?? 'Client à identifier', 'Nouveau', Icons.support_agent))); toast('Demande ajoutée au suivi.'); }
    await _disposeDialogControllers([title]);
  }
}

class _Client { final String name, email, account; final double balance; final String kyc; final int? accountId; _Client(this.name, this.email, this.account, this.balance, this.kyc, {this.accountId}); }
class _Operation { final String label, client; final double amount; final DateTime date; final String status; final int? operationId; final bool isTransfer; _Operation(this.label, this.client, this.amount, this.date, this.status, {this.operationId, this.isTransfer = false}); }
class _Request { final String title, client; String status; final IconData icon; _Request(this.title, this.client, this.status, this.icon); }
