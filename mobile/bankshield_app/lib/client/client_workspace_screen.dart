import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import '../main.dart' show LoginScreen, green, navy, rawbankGradient, rawbankOrange, rawbankYellow;

Future<void> _disposeDialogControllers(List<TextEditingController> controllers) async {
  // showDialog completes when pop starts; let the reverse transition detach fields.
  await Future<void>.delayed(const Duration(milliseconds: 250));
  for (final controller in controllers) {
    controller.dispose();
  }
}

class ClientWorkspaceScreen extends StatefulWidget {
  final String token;
  final String baseUrl;
  final String initialName;

  const ClientWorkspaceScreen({
    super.key,
    required this.token,
    required this.baseUrl,
    required this.initialName,
  });

  @override
  State<ClientWorkspaceScreen> createState() => _ClientWorkspaceScreenState();
}

class _ClientWorkspaceScreenState extends State<ClientWorkspaceScreen> {
  int tab = 0;
  bool loading = true;
  bool submitting = false;
  String? error;
  Map<String, dynamic> overview = {};
  List<Map<String, dynamic>> transactions = [];
  List<Map<String, dynamic>> beneficiaries = [];
  List<Map<String, dynamic>> tickets = [];
  int? senderId;
  int? receiverId;
  final amountController = TextEditingController();
  final noteController = TextEditingController();

  Map<String, String> get headers => {
        'Authorization': 'Bearer ${widget.token}',
        'Content-Type': 'application/json',
      };

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    amountController.dispose();
    noteController.dispose();
    super.dispose();
  }

  Future<dynamic> _request(String method, String path,
      {Map<String, dynamic>? body}) async {
    final uri = Uri.parse('${widget.baseUrl}$path');
    final response = switch (method) {
      'POST' => await http.post(uri, headers: headers, body: jsonEncode(body)),
      'PATCH' => await http.patch(uri, headers: headers, body: jsonEncode(body)),
      'PUT' => await http.put(uri, headers: headers, body: jsonEncode(body)),
      _ => await http.get(uri, headers: headers),
    };
    final decoded = response.bodyBytes.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(utf8.decode(response.bodyBytes));
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = decoded is Map ? decoded['detail'] : null;
      throw Exception(message?.toString() ?? 'Erreur serveur (${response.statusCode}).');
    }
    return decoded;
  }

  Future<void> _load() async {
    if (mounted && !loading) setState(() { loading = true; error = null; });
    try {
      final results = await Future.wait([
        _request('GET', '/client/overview'),
        _request('GET', '/client/transactions'),
        _request('GET', '/client/beneficiaries'),
        _request('GET', '/client/support'),
      ]);
      if (!mounted) return;
      setState(() {
        overview = results[0] as Map<String, dynamic>;
        transactions = (results[1] as List).cast<Map<String, dynamic>>();
        beneficiaries = (results[2] as List).cast<Map<String, dynamic>>();
        tickets = (results[3] as List).cast<Map<String, dynamic>>();
        final accounts = (overview['accounts'] as List).cast<Map<String, dynamic>>();
        if (senderId == null || !accounts.any((a) => a['id'] == senderId)) {
          senderId = accounts.isEmpty ? null : accounts.first['id'] as int;
        }
        if (receiverId == null || !beneficiaries.any((b) => b['account_id'] == receiverId)) {
          receiverId = beneficiaries.isEmpty ? null : beneficiaries.first['account_id'] as int;
        }
        loading = false;
      });
    } catch (e) {
      if (mounted) setState(() {
        loading = false;
        error = e.toString().replaceFirst('Exception: ', '');
      });
    }
  }

  void _toast(String message) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));

  String _money(dynamic amount) {
    final value = double.tryParse(amount?.toString() ?? '') ?? 0;
    final parts = value.toStringAsFixed(2).split('.');
    final whole = parts[0].replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ' ',
    );
    return '$whole,${parts[1]} \$';
  }

  String _date(dynamic raw) {
    final date = DateTime.tryParse(raw?.toString() ?? '')?.toLocal();
    if (date == null) return 'Date indisponible';
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(date.day)}/${two(date.month)}/${date.year} · ${two(date.hour)}:${two(date.minute)}';
  }

  String _status(String status) => switch (status) {
        'COMPLETED' => 'Terminé',
        'BLOCKED' => 'Refusé',
        'PENDING' => 'En attente de validation',
        _ => status,
      };

  @override
  Widget build(BuildContext context) {
    final user = overview['profile'] as Map<String, dynamic>? ?? {};
    final name = (user['full_name'] as String?) ?? widget.initialName;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: navy,
        foregroundColor: Colors.white,
        title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('RAWBANKSHIELD IA', style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: 1)),
          Text('Bonjour ${name.split(' ').first}', style: const TextStyle(fontSize: 12, color: Colors.white70)),
        ]),
        actions: [
          IconButton(tooltip: 'Actualiser', onPressed: _load, icon: const Icon(Icons.refresh)),
          IconButton(tooltip: 'Déconnexion', onPressed: _logout, icon: const Icon(Icons.logout)),
        ],
      ),
      body: loading
          ? const Center(child: CircularProgressIndicator())
          : error != null
              ? _errorView()
              : IndexedStack(index: tab, children: [
                  _home(), _accounts(), _transfer(), _profile(user),
                ]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (value) => setState(() => tab = value),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home), label: 'Accueil'),
          NavigationDestination(icon: Icon(Icons.account_balance_wallet_outlined), selectedIcon: Icon(Icons.account_balance_wallet), label: 'Comptes'),
          NavigationDestination(icon: Icon(Icons.swap_horiz), selectedIcon: Icon(Icons.swap_horiz), label: 'Virement'),
          NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Profil'),
        ],
      ),
    );
  }

  Widget _errorView() => Center(child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.cloud_off_outlined, size: 48, color: navy),
          const SizedBox(height: 12), Text(error!, textAlign: TextAlign.center),
          const SizedBox(height: 16), FilledButton(onPressed: _load, child: const Text('Réessayer')),
        ]),
      ));

  Widget _home() {
    final accounts = (overview['accounts'] as List? ?? const []).cast<Map<String, dynamic>>();
    return RefreshIndicator(onRefresh: _load, child: ListView(padding: const EdgeInsets.all(16), children: [
      Container(padding: const EdgeInsets.all(22), decoration: BoxDecoration(gradient: rawbankGradient, borderRadius: BorderRadius.circular(22), boxShadow: [BoxShadow(color: rawbankOrange.withAlpha(40), blurRadius: 20, offset: const Offset(0, 8))]), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Solde total disponible', style: TextStyle(color: Color(0xCC151515), fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Text(_money(overview['total_balance']), style: const TextStyle(color: navy, fontSize: 30, fontWeight: FontWeight.w900)),
        const SizedBox(height: 16),
        Row(children: [
          const Icon(Icons.shield_outlined, color: navy, size: 18), const SizedBox(width: 7),
          const Expanded(child: Text('Vos opérations sont protégées', style: TextStyle(color: Color(0xCC151515), fontSize: 12))),
          FilledButton.tonalIcon(onPressed: () => setState(() => tab = 2), icon: const Icon(Icons.arrow_forward, size: 17), label: const Text('Virement')),
        ]),
      ])),
      const SizedBox(height: 14),
      Row(children: [
        Expanded(child: _metric('Mes comptes', '${accounts.length}', Icons.account_balance_wallet_outlined)),
        const SizedBox(width: 10),
        Expanded(child: _metric('À valider', '${overview['pending_transfers'] ?? 0}', Icons.pending_actions)),
      ]),
      _section('Mes comptes'),
      if (accounts.isEmpty) _empty('Aucun compte bancaire associé.') else ...accounts.map(_accountCard),
      _section('Activité récente'),
      if (transactions.isEmpty) _empty('Vos opérations apparaîtront ici.') else ...transactions.take(5).map(_transactionCard),
      const SizedBox(height: 12),
      OutlinedButton.icon(onPressed: () => setState(() => tab = 3), icon: const Icon(Icons.support_agent), label: const Text('Contacter l’assistance')),
    ]));
  }

  Widget _accounts() {
    final accounts = (overview['accounts'] as List? ?? const []).cast<Map<String, dynamic>>();
    return RefreshIndicator(onRefresh: _load, child: ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Mes comptes', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: navy)),
      const SizedBox(height: 4), const Text('Consultez vos soldes et les détails de vos comptes.'),
      const SizedBox(height: 12), ...accounts.map(_accountCard),
      _section('Historique des opérations'),
      if (transactions.isEmpty) _empty('Aucune opération pour le moment.') else ...transactions.map(_transactionCard),
    ]));
  }

  Widget _accountCard(Map<String, dynamic> account) => Card(
        elevation: 0, color: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Color(0xFFE8E6E0))),
        child: ListTile(
          leading: CircleAvatar(backgroundColor: rawbankYellow.withAlpha(60), foregroundColor: navy, child: const Icon(Icons.account_balance)),
          title: Text(account['account_number']?.toString() ?? 'Compte bancaire', style: const TextStyle(fontWeight: FontWeight.bold)),
          subtitle: const Text('Compte courant · USD'),
          trailing: Text(_money(account['balance']), style: const TextStyle(fontWeight: FontWeight.bold, color: navy)),
          onTap: () => Clipboard.setData(ClipboardData(text: account['account_number']?.toString() ?? '')),
        ),
      );

  Widget _transactionCard(Map<String, dynamic> transaction) {
    final incoming = transaction['direction'] == 'INCOMING';
    final status = transaction['status']?.toString() ?? '';
    final color = status == 'COMPLETED' ? green : status == 'BLOCKED' ? const Color(0xFFB91C1C) : const Color(0xFF9A6B00);
    return Card(elevation: 0, color: Colors.white, child: ListTile(
      leading: CircleAvatar(backgroundColor: color.withAlpha(24), child: Icon(incoming ? Icons.south_west : Icons.north_east, color: color)),
      title: Text(incoming ? 'Virement reçu' : 'Virement envoyé', style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text('Compte lié #${transaction['counterparty_account_id']} · ${_date(transaction['created_at'])}\n${_status(status)}'),
      isThreeLine: true,
      trailing: Text('${incoming ? '+' : '−'}${_money(transaction['amount'])}', style: TextStyle(fontWeight: FontWeight.bold, color: incoming ? green : navy)),
    ));
  }

  Widget _transfer() {
    final accounts = (overview['accounts'] as List? ?? const []).cast<Map<String, dynamic>>();
    return ListView(padding: const EdgeInsets.all(16), children: [
      const Text('Nouveau virement', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: navy)),
      const SizedBox(height: 5), const Text('Les virements sont soumis aux contrôles de sécurité avant exécution.'),
      const SizedBox(height: 18),
      DropdownButtonFormField<int>(
        initialValue: accounts.any((a) => a['id'] == senderId) ? senderId : null,
        decoration: const InputDecoration(labelText: 'Compte à débiter', prefixIcon: Icon(Icons.account_balance_wallet_outlined)),
        items: accounts.map((a) => DropdownMenuItem<int>(value: a['id'] as int, child: Text('${a['account_number']} · ${_money(a['balance'])}'))).toList(),
        onChanged: (value) => setState(() => senderId = value),
      ),
      const SizedBox(height: 12),
      DropdownButtonFormField<int>(
        initialValue: beneficiaries.any((b) => b['account_id'] == receiverId) ? receiverId : null,
        decoration: const InputDecoration(labelText: 'Bénéficiaire', prefixIcon: Icon(Icons.person_outline)),
        items: beneficiaries.map((b) => DropdownMenuItem<int>(value: b['account_id'] as int, child: Text('${b['full_name']} · ${b['account_number']}'))).toList(),
        onChanged: (value) => setState(() => receiverId = value),
      ),
      if (beneficiaries.isEmpty) const Padding(padding: EdgeInsets.only(top: 8), child: Text('Aucun bénéficiaire disponible pour le moment.')),
      const SizedBox(height: 12),
      TextField(controller: amountController, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Montant', prefixIcon: Icon(Icons.payments_outlined), suffixText: 'USD')),
      const SizedBox(height: 12),
      TextField(controller: noteController, maxLength: 160, decoration: const InputDecoration(labelText: 'Motif (facultatif)', prefixIcon: Icon(Icons.notes_outlined))),
      const SizedBox(height: 10),
      SizedBox(height: 52, child: FilledButton.icon(onPressed: submitting ? null : _submitTransfer, icon: submitting ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.lock_outline), label: const Text('Confirmer le virement'))),
      const SizedBox(height: 12),
      const Text('La demande apparaîtra dans votre historique avec son statut de validation.', style: TextStyle(color: Colors.black54, fontSize: 12)),
    ]);
  }

  Future<void> _submitTransfer() async {
    final amount = double.tryParse(amountController.text.trim().replaceAll(',', '.'));
    if (senderId == null || receiverId == null) { _toast('Sélectionnez le compte source et le bénéficiaire.'); return; }
    if (senderId == receiverId) { _toast('Choisissez deux comptes différents.'); return; }
    if (amount == null || amount <= 0) { _toast('Saisissez un montant valide.'); return; }
    setState(() => submitting = true);
    try {
      await _request('POST', '/client/transfers', body: {
        'sender_account_id': senderId, 'receiver_account_id': receiverId,
        'amount': amount, 'note': noteController.text.trim(),
      });
      amountController.clear(); noteController.clear();
      await _load();
      if (mounted) { setState(() => tab = 1); _toast('Demande de virement transmise.'); }
    } catch (e) {
      _toast(e.toString().replaceFirst('Exception: ', ''));
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  Widget _profile(Map<String, dynamic> user) => ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Mon espace', style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold, color: navy)),
        const SizedBox(height: 12),
        Card(elevation: 0, color: Colors.white, child: Column(children: [
          ListTile(leading: const CircleAvatar(backgroundColor: navy, foregroundColor: Colors.white, child: Icon(Icons.person_outline)), title: Text(user['full_name']?.toString() ?? widget.initialName, style: const TextStyle(fontWeight: FontWeight.bold)), subtitle: Text(user['email']?.toString() ?? ''), trailing: IconButton(tooltip: 'Modifier le nom', onPressed: () => _editName(user['full_name']?.toString() ?? widget.initialName), icon: const Icon(Icons.edit_outlined))),
          const Divider(height: 1),
          ListTile(leading: const Icon(Icons.lock_outline, color: navy), title: const Text('Sécurité du compte'), subtitle: const Text('Modifier votre mot de passe'), trailing: const Icon(Icons.chevron_right), onTap: _changePassword),
        ])),
        _section('Assistance'),
        FilledButton.tonalIcon(onPressed: _newTicket, icon: const Icon(Icons.support_agent), label: const Text('Créer une demande d’assistance')),
        if (tickets.isNotEmpty) ...[
          _section('Mes demandes'),
          ...tickets.map((ticket) => Card(elevation: 0, color: Colors.white, child: ListTile(leading: const Icon(Icons.chat_bubble_outline, color: navy), title: Text(ticket['title']?.toString() ?? ''), subtitle: Text('${ticket['status']} · ${_date(ticket['created_at'])}')))),
        ],
        const SizedBox(height: 12),
        OutlinedButton.icon(onPressed: _logout, icon: const Icon(Icons.logout), label: const Text('Se déconnecter')),
      ]);

  Future<void> _editName(String current) async {
    final controller = TextEditingController(text: current);
    final value = await showDialog<String>(context: context, builder: (ctx) => AlertDialog(title: const Text('Modifier mon nom'), content: TextField(controller: controller, decoration: const InputDecoration(labelText: 'Nom complet')), actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Annuler')), FilledButton(onPressed: () => Navigator.pop(ctx, controller.text.trim()), child: const Text('Enregistrer'))]));
    if (value == null || value.length < 2) { await _disposeDialogControllers([controller]); return; }
    try { await _request('PATCH', '/client/profile', body: {'full_name': value}); await _load(); _toast('Profil mis à jour.'); }
    catch (e) { _toast(e.toString().replaceFirst('Exception: ', '')); }
    await _disposeDialogControllers([controller]);
  }

  Future<void> _changePassword() async {
    final current = TextEditingController(); final next = TextEditingController();
    final form = GlobalKey<FormState>();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(title: const Text('Changer le mot de passe'), content: Form(key: form, child: Column(mainAxisSize: MainAxisSize.min, children: [TextFormField(controller: current, obscureText: true, decoration: const InputDecoration(labelText: 'Mot de passe actuel'), validator: (v) => v == null || v.isEmpty ? 'Champ obligatoire' : null), const SizedBox(height: 12), TextFormField(controller: next, obscureText: true, decoration: const InputDecoration(labelText: 'Nouveau mot de passe'), validator: (v) => v == null || v.length < 8 ? '8 caractères minimum' : null)])), actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')), FilledButton(onPressed: () { if (form.currentState!.validate()) Navigator.pop(ctx, true); }, child: const Text('Modifier'))]));
    if (ok == true) {
      try { await _request('PUT', '/client/password', body: {'current_password': current.text, 'new_password': next.text}); _toast('Mot de passe modifié.'); }
      catch (e) { _toast(e.toString().replaceFirst('Exception: ', '')); }
    }
    await _disposeDialogControllers([current, next]);
  }

  Future<void> _newTicket() async {
    final title = TextEditingController(); final message = TextEditingController();
    final form = GlobalKey<FormState>();
    final ok = await showDialog<bool>(context: context, builder: (ctx) => AlertDialog(title: const Text('Contacter l’assistance'), content: Form(key: form, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [TextFormField(controller: title, decoration: const InputDecoration(labelText: 'Sujet'), validator: (v) => v == null || v.trim().length < 3 ? 'Précisez le sujet' : null), const SizedBox(height: 12), TextFormField(controller: message, maxLines: 4, decoration: const InputDecoration(labelText: 'Votre message'), validator: (v) => v == null || v.trim().length < 5 ? 'Décrivez votre demande' : null)]))), actions: [TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Annuler')), FilledButton(onPressed: () { if (form.currentState!.validate()) Navigator.pop(ctx, true); }, child: const Text('Envoyer'))]));
    if (ok == true) {
      try { await _request('POST', '/client/support', body: {'title': title.text.trim(), 'message': message.text.trim()}); await _load(); _toast('Demande transmise à l’assistance.'); }
      catch (e) { _toast(e.toString().replaceFirst('Exception: ', '')); }
    }
    await _disposeDialogControllers([title, message]);
  }

  Widget _metric(String label, String value, IconData icon) => Card(elevation: 0, color: Colors.white, child: Padding(padding: const EdgeInsets.all(14), child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Icon(icon, color: navy), const SizedBox(height: 10), Text(value, style: const TextStyle(fontSize: 21, fontWeight: FontWeight.bold, color: navy)), Text(label, style: const TextStyle(color: Colors.black54, fontSize: 12))])));
  Widget _section(String title) => Padding(padding: const EdgeInsets.fromLTRB(0, 22, 0, 10), child: Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: navy)));
  Widget _empty(String text) => Padding(padding: const EdgeInsets.all(20), child: Center(child: Text(text, textAlign: TextAlign.center, style: const TextStyle(color: Colors.black54))));

  void _logout() => Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (_) => false,
      );
}
