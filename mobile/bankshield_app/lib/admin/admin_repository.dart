import 'dart:convert';

import 'package:http/http.dart' as http;

import 'admin_models.dart';

abstract class AdminRepository {
  Future<AdminStats> fetchStats();
  Future<List<AdminUser>> fetchUsers();
  Future<List<AdminTransaction>> fetchTransactions();
  Future<List<SecurityEventItem>> fetchSecurityEvents();
}

/// Données de démonstration (backend non relié à l'app pour l'instant).
class MockAdminRepository implements AdminRepository {
  @override
  Future<AdminStats> fetchStats() async {
    await Future.delayed(const Duration(milliseconds: 400));
    return const AdminStats(
      totalUsers: 128,
      totalAccounts: 154,
      totalTransactions: 1342,
      totalVolume: 482350.75,
      blockedTransactions: 9,
      criticalEvents: 2,
    );
  }

  @override
  Future<List<AdminUser>> fetchUsers() async {
    await Future.delayed(const Duration(milliseconds: 300));
    return const [
      AdminUser(id: 1, fullName: 'Admin BankShield', email: 'admin@bankshield.io', role: 'ADMIN'),
      AdminUser(id: 2, fullName: 'Awa Diallo', email: 'awa.diallo@mail.com', role: 'CLIENT'),
      AdminUser(id: 3, fullName: 'Jean Moreau', email: 'jean.moreau@mail.com', role: 'CLIENT'),
      AdminUser(id: 4, fullName: 'Sara Benali', email: 'sara.benali@mail.com', role: 'CLIENT'),
      AdminUser(id: 5, fullName: 'Luc Martin', email: 'luc.martin@mail.com', role: 'CLIENT'),
    ];
  }

  @override
  Future<List<AdminTransaction>> fetchTransactions() async {
    await Future.delayed(const Duration(milliseconds: 300));
    final now = DateTime.now();
    return [
      AdminTransaction(id: 501, senderAccountId: 2, receiverAccountId: 3, amount: 250.00, status: 'COMPLETED', createdAt: now.subtract(const Duration(minutes: 12))),
      AdminTransaction(id: 500, senderAccountId: 4, receiverAccountId: 9, amount: 9800.00, status: 'BLOCKED', createdAt: now.subtract(const Duration(hours: 1))),
      AdminTransaction(id: 499, senderAccountId: 3, receiverAccountId: 2, amount: 45.90, status: 'COMPLETED', createdAt: now.subtract(const Duration(hours: 3))),
      AdminTransaction(id: 498, senderAccountId: 5, receiverAccountId: 2, amount: 1200.00, status: 'PENDING', createdAt: now.subtract(const Duration(hours: 5))),
    ];
  }

  @override
  Future<List<SecurityEventItem>> fetchSecurityEvents() async {
    await Future.delayed(const Duration(milliseconds: 300));
    final now = DateTime.now();
    return [
      SecurityEventItem(id: 1, eventType: 'BRUTE_FORCE', severity: 'CRITICAL', description: '12 tentatives de connexion échouées sur awa.diallo@mail.com en 2 min.', createdAt: now.subtract(const Duration(minutes: 20))),
      SecurityEventItem(id: 2, eventType: 'SUSPICIOUS_TRANSFER', severity: 'HIGH', description: 'Virement de 9 800 USD vers un compte jamais utilisé (bloqué).', createdAt: now.subtract(const Duration(hours: 1))),
      SecurityEventItem(id: 3, eventType: 'NEW_DEVICE', severity: 'MEDIUM', description: 'Connexion depuis un nouvel appareil pour jean.moreau@mail.com.', createdAt: now.subtract(const Duration(hours: 4))),
      SecurityEventItem(id: 4, eventType: 'PIN_CHANGED', severity: 'LOW', description: 'Le code PIN de sara.benali@mail.com a été modifié.', createdAt: now.subtract(const Duration(days: 1))),
    ];
  }
}

/// Implémentation réelle : appelle les endpoints /admin du backend FastAPI.
class ApiAdminRepository implements AdminRepository {
  final String baseUrl; // ex. http://10.0.2.2:8000 (émulateur Android)
  final String token; // JWT d'un utilisateur ADMIN

  ApiAdminRepository({required this.baseUrl, required this.token});

  Map<String, String> get _headers => {'Authorization': 'Bearer $token'};

  Future<dynamic> _get(String path) async {
    final res = await http.get(Uri.parse('$baseUrl$path'), headers: _headers);
    if (res.statusCode == 401 || res.statusCode == 403) {
      throw Exception('Accès refusé : droits administrateur requis.');
    }
    if (res.statusCode != 200) {
      throw Exception('Erreur serveur (${res.statusCode}).');
    }
    return jsonDecode(utf8.decode(res.bodyBytes));
  }

  @override
  Future<AdminStats> fetchStats() async =>
      AdminStats.fromJson(await _get('/admin/stats') as Map<String, dynamic>);

  @override
  Future<List<AdminUser>> fetchUsers() async =>
      (await _get('/admin/users') as List).map((e) => AdminUser.fromJson(e)).toList();

  @override
  Future<List<AdminTransaction>> fetchTransactions() async =>
      (await _get('/admin/transactions') as List).map((e) => AdminTransaction.fromJson(e)).toList();

  @override
  Future<List<SecurityEventItem>> fetchSecurityEvents() async =>
      (await _get('/admin/security-events') as List).map((e) => SecurityEventItem.fromJson(e)).toList();
}
