/// Negocio (plan Emprendedor): clientes, cotizaciones y documentos de cobro, cifrados con la clave del hogar.
/// NO son facturas fiscales. Mismo formato que la web (frontend/src/app/features/business).
library;

import '../core/money/decimal.dart';
import 'household_repository.dart';

// ── Modelos ──

class Party {
  const Party({this.name = '', this.taxId = '', this.email = '', this.phone = '', this.address = '', this.notes = ''});
  final String name, taxId, email, phone, address, notes;

  factory Party.fromJson(Map<String, dynamic> j) => Party(name: '${j['name'] ?? ''}', taxId: '${j['taxId'] ?? ''}', email: '${j['email'] ?? ''}', phone: '${j['phone'] ?? ''}', address: '${j['address'] ?? ''}', notes: '${j['notes'] ?? ''}');
  Map<String, dynamic> toJson() => {'name': name, 'taxId': taxId, 'email': email, 'phone': phone, 'address': address, 'notes': notes};

  /// Los cinco datos que se copian dentro de cada documento.
  Map<String, dynamic> snapshot() => {'name': name, 'taxId': taxId, 'email': email, 'phone': phone, 'address': address};
}

class Client extends Party {
  const Client({required this.id, required this.revision, super.name, super.taxId, super.email, super.phone, super.address, super.notes});
  final String id, revision;
}

class Issuer extends Party {
  const Issuer({required this.id, required this.revision, super.name, super.taxId, super.email, super.phone, super.address, this.defaultTaxPct = '7', this.defaultTerms = '', this.template = 'classic', this.palette = 'black'});
  final String id, revision, defaultTaxPct, defaultTerms;

  /// Plantilla de los documentos (nombre de PdfTemplate), la misma en la web y en la app.
  final String template;

  /// Color de los documentos (nombre de PdfPalette).
  final String palette;

  @override
  Map<String, dynamic> toJson() => {...super.toJson(), 'defaultTaxPct': defaultTaxPct, 'defaultTerms': defaultTerms, 'template': template, 'palette': palette};
}

class DocItem {
  const DocItem({this.description = '', this.quantity = '1', this.unitPrice = '', this.discountPct = '0', this.taxPct = '0'});
  final String description, quantity, unitPrice, discountPct, taxPct;

  factory DocItem.fromJson(Map<String, dynamic> j) => DocItem(description: '${j['description'] ?? ''}', quantity: '${j['quantity'] ?? '1'}', unitPrice: '${j['unitPrice'] ?? ''}', discountPct: '${j['discountPct'] ?? '0'}', taxPct: '${j['taxPct'] ?? '0'}');
  Map<String, dynamic> toJson() => {'description': description, 'quantity': quantity, 'unitPrice': unitPrice, 'discountPct': discountPct, 'taxPct': taxPct};

  /// Una línea con descripción, cantidad y precio válidos (las vacías se ignoran).
  bool get filled => description.trim().isNotEmpty && parseDecimalInput(unitPrice) != null && parseDecimalInput(quantity) != null;
}

class BizDoc {
  const BizDoc({
    required this.id,
    required this.kind,
    required this.status,
    required this.number,
    required this.issueDate,
    required this.dueDate,
    required this.currency,
    required this.clientId,
    required this.revision,
    required this.issuer,
    required this.client,
    required this.items,
    required this.notes,
    required this.terms,
    required this.paidAt,
  });
  final String id, kind, status, issueDate, currency, revision;
  final String? dueDate, clientId, paidAt;
  final int? number;
  final Party issuer, client;
  final List<DocItem> items;
  final String notes, terms;

  bool get isQuote => kind == 'QUOTE';
  bool get isDraft => status == 'DRAFT';
  String get kindLabel => isQuote ? 'Cotización' : 'Documento de cobro';
  String get title => number == null ? kindLabel : '$kindLabel ${docNumber(number)}';
  DocTotals get totals => documentTotals([for (final i in items) if (i.filled) i]);

  Map<String, dynamic> payload({String? paidAtOverride, bool clearPaid = false}) => docPayload(issuer: issuer, client: client, items: items, notes: notes, terms: terms, paidAt: clearPaid ? null : (paidAtOverride ?? paidAt));
}

Map<String, dynamic> docPayload({required Party issuer, required Party client, required List<DocItem> items, required String notes, required String terms, String? paidAt}) => {
      'issuer': issuer.snapshot(),
      'client': client.snapshot(),
      'items': [for (final i in items) i.toJson()],
      'notes': notes,
      'terms': terms,
      'paidAt': paidAt,
      'transactionId': null,
    };

class Business {
  const Business({required this.entitled, required this.issuer, required this.clients, required this.documents});
  final bool entitled;
  final Issuer? issuer;
  final List<Client> clients;
  final List<BizDoc> documents;
  bool get enabled => issuer != null;
}

String docNumber(int? n) => n == null ? '' : n.toString().padLeft(4, '0');

// ── Importes: aritmética exacta (BigInt), igual que la web (business-math.ts) ──

final _s = BigInt.from(10000);
final _hundred = BigInt.from(100);

BigInt _units(String input) {
  final v = parseDecimalInput(input);
  if (v == null) return BigInt.zero;
  final neg = v.startsWith('-');
  final parts = v.replaceFirst('-', '').split('.');
  final u = BigInt.parse(parts[0].isEmpty ? '0' : parts[0]) * _s + BigInt.parse(('${parts.length > 1 ? parts[1] : ''}0000').substring(0, 4));
  return neg ? -u : u;
}

/// División redondeada a la mitad hacia arriba (en valor absoluto).
BigInt _roundDiv(BigInt n, BigInt d) {
  final neg = n < BigInt.zero;
  final abs = neg ? -n : n;
  final q = (abs * BigInt.two + d) ~/ (d * BigInt.two);
  return neg ? -q : q;
}

String centsToString(BigInt cents) {
  final neg = cents < BigInt.zero;
  final abs = neg ? -cents : cents;
  return '${neg ? '-' : ''}${abs ~/ _hundred}.${(abs % _hundred).toString().padLeft(2, '0')}';
}

class LineTotals {
  const LineTotals(this.gross, this.discount, this.net, this.tax);
  final BigInt gross, discount, net, tax;
  BigInt get total => net + tax;
}

LineTotals lineTotals(DocItem i) {
  final gross = _roundDiv(_units(i.quantity) * _units(i.unitPrice), _s * _hundred);
  final discount = _roundDiv(gross * _units(i.discountPct), _hundred * _s);
  final net = gross - discount;
  final tax = _roundDiv(net * _units(i.taxPct), _hundred * _s);
  return LineTotals(gross, discount, net, tax);
}

class DocTotals {
  const DocTotals(this.subtotal, this.discount, this.tax, this.total);
  final String subtotal, discount, tax, total;
}

DocTotals documentTotals(List<DocItem> items) {
  var gross = BigInt.zero, discount = BigInt.zero, tax = BigInt.zero;
  for (final l in items.map(lineTotals)) {
    gross += l.gross;
    discount += l.discount;
    tax += l.tax;
  }
  return DocTotals(centsToString(gross), centsToString(discount), centsToString(tax), centsToString(gross - discount + tax));
}

/// Impuestos por tasa ("7" → monto), de menor a mayor.
List<({String rate, String amount})> taxByRate(List<DocItem> items) {
  final map = <String, BigInt>{};
  for (final i in items) {
    final rate = parseDecimalInput(i.taxPct) ?? '0';
    final t = lineTotals(i).tax;
    if (t != BigInt.zero) map[rate] = (map[rate] ?? BigInt.zero) + t;
  }
  final keys = map.keys.toList()..sort((a, b) => (double.tryParse(a) ?? 0).compareTo(double.tryParse(b) ?? 0));
  return [for (final k in keys) (rate: k, amount: centsToString(map[k]!))];
}

// ── Repositorio ──

extension BusinessRepo on HouseholdRepository {
  String get _b => '/api/households/$id/business';

  Future<Business> business() async {
    final res = await api.get(_b) as Map<String, dynamic>;
    Issuer? issuer;
    final clients = <Client>[];
    for (final c in (res['clients'] as List).cast<Map<String, dynamic>>()) {
      final cid = c['id'] as String;
      final p = open('business_clients', cid, c['payload'] as String, (c['keyVersion'] as num).toInt());
      final party = Party.fromJson(p);
      final rev = c['revision'].toString();
      if (c['isIssuer'] == true) {
        issuer = Issuer(id: cid, revision: rev, name: party.name, taxId: party.taxId, email: party.email, phone: party.phone, address: party.address, defaultTaxPct: '${p['defaultTaxPct'] ?? '7'}', defaultTerms: '${p['defaultTerms'] ?? ''}', template: '${p['template'] ?? 'classic'}', palette: '${p['palette'] ?? 'black'}');
      } else {
        clients.add(Client(id: cid, revision: rev, name: party.name, taxId: party.taxId, email: party.email, phone: party.phone, address: party.address, notes: party.notes));
      }
    }
    final docs = <BizDoc>[];
    for (final d in (res['documents'] as List).cast<Map<String, dynamic>>()) {
      final did = d['id'] as String;
      final p = open('business_documents', did, d['payload'] as String, (d['keyVersion'] as num).toInt());
      docs.add(BizDoc(
        id: did,
        kind: d['kind'] as String,
        status: d['status'] as String,
        number: (d['number'] as num?)?.toInt(),
        issueDate: d['issueDate'] as String,
        dueDate: d['dueDate'] as String?,
        currency: d['currency'] as String,
        clientId: d['clientId'] as String?,
        revision: d['revision'].toString(),
        issuer: Party.fromJson((p['issuer'] as Map?)?.cast<String, dynamic>() ?? const {}),
        client: Party.fromJson((p['client'] as Map?)?.cast<String, dynamic>() ?? const {}),
        items: [for (final i in (p['items'] as List? ?? const [])) DocItem.fromJson((i as Map).cast<String, dynamic>())],
        notes: '${p['notes'] ?? ''}',
        terms: '${p['terms'] ?? ''}',
        paidAt: p['paidAt'] as String?,
      ));
    }
    return Business(entitled: res['entitled'] == true, issuer: issuer, clients: clients, documents: docs);
  }

  Future<void> saveIssuer(Issuer? existing, Issuer data) async {
    if (existing != null) {
      final s = seal('business_clients', existing.id, data.toJson());
      await api.put('$_b/clients/${existing.id}', {'expectedRevision': existing.revision, 'payload': s.payload, 'keyVersion': s.keyVersion});
      return;
    }
    final rowId = newId();
    final s = seal('business_clients', rowId, data.toJson());
    await api.post('$_b/clients', {'id': rowId, 'isIssuer': true, 'payload': s.payload, 'keyVersion': s.keyVersion});
  }

  Future<void> saveClient(Client? existing, Party data) async {
    if (existing != null) {
      final s = seal('business_clients', existing.id, data.toJson());
      await api.put('$_b/clients/${existing.id}', {'expectedRevision': existing.revision, 'payload': s.payload, 'keyVersion': s.keyVersion});
      return;
    }
    final rowId = newId();
    final s = seal('business_clients', rowId, data.toJson());
    await api.post('$_b/clients', {'id': rowId, 'isIssuer': false, 'payload': s.payload, 'keyVersion': s.keyVersion});
  }

  Future<void> removeClient(Client c) => api.delete('$_b/clients/${c.id}', query: {'expectedRevision': c.revision});

  /// Crea un borrador, o actualiza el borrador `existing`.
  Future<void> saveDocument({BizDoc? existing, required String kind, required String? clientId, required String issueDate, required String? dueDate, required String currency, required Map<String, dynamic> payload}) async {
    if (existing != null) {
      final s = seal('business_documents', existing.id, payload);
      await api.put('$_b/documents/${existing.id}', {'expectedRevision': existing.revision, 'clientId': clientId, 'issueDate': issueDate, 'dueDate': dueDate, 'currency': currency, 'payload': s.payload, 'keyVersion': s.keyVersion});
      return;
    }
    final rowId = newId();
    final s = seal('business_documents', rowId, payload);
    await api.post('$_b/documents', {'id': rowId, 'kind': kind, 'clientId': clientId, 'issueDate': issueDate, 'dueDate': dueDate, 'currency': currency, 'payload': s.payload, 'keyVersion': s.keyVersion});
  }

  /// Cambia el estado; al emitir, el servidor asigna el número consecutivo. Con `payload`, también actualiza el contenido.
  Future<void> setDocStatus(BizDoc d, String status, {Map<String, dynamic>? payload}) {
    final body = <String, dynamic>{'expectedRevision': d.revision, 'status': status};
    if (payload != null) {
      final s = seal('business_documents', d.id, payload);
      body['payload'] = s.payload;
      body['keyVersion'] = s.keyVersion;
    }
    return api.post('$_b/documents/${d.id}/status', body);
  }

  Future<void> removeDraft(BizDoc d) => api.delete('$_b/documents/${d.id}', query: {'expectedRevision': d.revision});
}
