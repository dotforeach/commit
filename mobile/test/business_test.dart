import 'dart:convert';
import 'dart:io';

import 'package:commit_mobile/data/business.dart';
import 'package:flutter_test/flutter_test.dart';

// Los vectores los genera la web (tool/business_vectors.mjs, con business-math.ts real): los importes deben coincidir al centavo.
void main() {
  final vectors = (jsonDecode(File('test/fixtures/business_vectors.json').readAsStringSync()) as List).cast<Map<String, dynamic>>();
  List<DocItem> itemsOf(Map<String, dynamic> v) => [for (final i in (v['items'] as List)) DocItem.fromJson((i as Map).cast<String, dynamic>())];

  test('importes iguales a los de la web (totales, líneas y desglose de impuestos)', () {
    for (final v in vectors) {
      final items = itemsOf(v);
      final t = documentTotals([for (final i in items) if (i.filled) i]);
      final w = v['totals'] as Map<String, dynamic>;
      expect([t.subtotal, t.discount, t.tax, t.total], [w['subtotal'], w['discount'], w['tax'], w['total']], reason: '${v['items']}');
      final lines = v['lines'] as List;
      for (var k = 0; k < items.length; k++) {
        final l = lineTotals(items[k]);
        final wl = lines[k] as Map<String, dynamic>;
        expect([l.gross, l.discount, l.net, l.tax, l.total].map((b) => b.toString()).toList(), [wl['gross'], wl['discount'], wl['net'], wl['tax'], wl['total']]);
      }
      final rates = taxByRate([for (final i in items) if (i.filled) i]);
      expect([for (final r in rates) '${r.rate}:${r.amount}'], [for (final r in (v['taxByRate'] as List)) '${(r as Map)['rate']}:${r['amount']}']);
    }
  });

  test('casos conocidos: ITBMS 7 %, descuento antes del impuesto y mitad hacia arriba', () {
    expect(documentTotals([const DocItem(description: 'a', quantity: '3', unitPrice: '19.99', taxPct: '7')]).total, '64.17');
    final l = lineTotals(const DocItem(description: 'a', unitPrice: '200', discountPct: '10', taxPct: '7'));
    expect(l.total.toString(), '19260');
    expect(documentTotals([const DocItem(description: 'a', unitPrice: '1.005')]).total, '1.01');
    expect(documentTotals(const []).total, '0.00');
    expect(docNumber(12), '0012');
    expect(docNumber(null), '');
  });

  test('el contenido del documento usa el mismo formato que la web', () {
    final p = docPayload(
      issuer: const Party(name: 'Estudio', taxId: '8-1-2', email: 'a@b.c', phone: '1', address: 'Calle'),
      client: const Party(name: 'Cliente'),
      items: const [DocItem(description: 'Logo', quantity: '2', unitPrice: '150', taxPct: '7')],
      notes: 'n',
      terms: 't',
    );
    expect(p.keys.toSet(), {'issuer', 'client', 'items', 'notes', 'terms', 'paidAt', 'transactionId'});
    expect((p['issuer'] as Map).keys.toSet(), {'name', 'taxId', 'email', 'phone', 'address'});
    expect(((p['items'] as List).first as Map).keys.toSet(), {'description', 'quantity', 'unitPrice', 'discountPct', 'taxPct'});
    final back = DocItem.fromJson(((p['items'] as List).first as Map).cast<String, dynamic>());
    expect(back.filled, isTrue);
  });
}
