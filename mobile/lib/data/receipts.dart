import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import '../core/api/api_client.dart';
import '../core/crypto/b64.dart';
import '../core/crypto/key_vault.dart';

/// Lo que extrajo la IA de un comprobante (ver backend/src/receipts/receipt.schema.ts).
class Receipt {
  const Receipt({required this.id, required this.createdAt, required this.source, required this.merchant, required this.total, required this.currency, required this.date, required this.category, required this.paymentMethod, required this.cardLast4, required this.documentType, required this.items, required this.notes, required this.confidence, required this.statementDue});
  final String id, createdAt, source, category, documentType;
  final String? merchant, total, currency, date, paymentMethod, cardLast4, notes, statementDue;
  final double confidence;
  final List<({String description, String? amount})> items;

  factory Receipt.fromJson(String id, String createdAt, Map<String, dynamic> j) {
    final e = (j['extraction'] as Map).cast<String, dynamic>();
    return Receipt(
      id: id,
      createdAt: createdAt,
      source: j['source'] as String? ?? 'upload',
      merchant: e['merchant'] as String?,
      total: e['total'] as String?,
      currency: e['currency'] as String?,
      date: e['date'] as String?,
      category: e['category'] as String? ?? 'other',
      paymentMethod: e['paymentMethod'] as String?,
      cardLast4: e['cardLast4'] as String?,
      documentType: e['documentType'] as String? ?? 'other',
      items: [for (final i in (e['items'] as List? ?? const []).cast<Map>()) (description: '${i['description']}', amount: i['amount'] as String?)],
      notes: e['notes'] as String?,
      confidence: (e['confidence'] as num?)?.toDouble() ?? 0,
      statementDue: (e['statement'] as Map?)?['totalDue'] as String?,
    );
  }
}

class WhatsappStatus {
  const WhatsappStatus({required this.configured, required this.number, required this.linked, required this.subscriptionActive, required this.subscriptionRequired, required this.monthlyLimit, required this.usedThisMonth, required this.extractionConfigured});
  final bool configured, linked, subscriptionActive, subscriptionRequired, extractionConfigured;
  final String? number;
  final int monthlyLimit, usedThisMonth;
  factory WhatsappStatus.fromJson(Map<String, dynamic> j) => WhatsappStatus(
        configured: j['configured'] as bool? ?? false,
        number: j['number'] as String?,
        linked: j['linked'] as bool? ?? false,
        subscriptionActive: (j['subscription'] as Map?)?['status'] == 'ACTIVE',
        subscriptionRequired: j['subscriptionRequired'] as bool? ?? false,
        monthlyLimit: (j['monthlyLimit'] as num?)?.toInt() ?? 0,
        usedThisMonth: (j['usedThisMonth'] as num?)?.toInt() ?? 0,
        extractionConfigured: j['extractionConfigured'] as bool? ?? false,
      );
}

/// Bandeja de comprobantes: llegan sellados con mi clave (WhatsApp o subidos desde la app) y se abren aquí.
class ReceiptsRepository {
  ReceiptsRepository(this.api, this.vault, this.userId);
  final ApiClient api;
  final KeyVault vault;
  final String userId;

  /// AAD del comprobante sellado con X-Wing. DEBE coincidir con backend/src/receipts/receipts.service.ts.
  static String aad(String userId) => 'finanzas:receipt:v1:$userId';

  Future<List<Receipt>> load() async {
    final res = await api.get('/api/me/receipts') as Map<String, dynamic>;
    final out = <Receipt>[];
    for (final i in (res['items'] as List).cast<Map<String, dynamic>>()) {
      try {
        final json = jsonDecode(utf8.decode(vault.openSealed(fromBase64(i['sealed'] as String), pqAad: aad(userId)))) as Map<String, dynamic>;
        out.add(Receipt.fromJson(i['id'] as String, '${i['createdAt']}', json));
      } catch (_) {
        // sellado con otra clave (p. ej. tras resetear las claves): no se puede abrir
      }
    }
    return out;
  }

  Future<void> remove(String id) => api.delete('/api/me/receipts/$id');

  Future<void> upload(String name, Uint8List bytes) => api.postForm('/api/me/receipts/upload', FormData.fromMap({'file': MultipartFile.fromBytes(bytes, filename: name)}));

  Future<WhatsappStatus> status() async => WhatsappStatus.fromJson(await api.get('/api/me/whatsapp') as Map<String, dynamic>);

  Future<({String code, String? waLink})> linkCode() async {
    final r = await api.post('/api/me/whatsapp/link-code', {'consent': true}) as Map<String, dynamic>;
    return (code: r['code'] as String, waLink: r['waLink'] as String?);
  }

  Future<void> unlink() => api.delete('/api/me/whatsapp');
}
