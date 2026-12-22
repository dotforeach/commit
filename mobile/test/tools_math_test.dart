import 'dart:convert';
import 'dart:io';

import 'package:commit_mobile/data/tools_math.dart';
import 'package:flutter_test/flutter_test.dart';

// Los vectores los genera la web (tool/tools_vectors.mjs, con tools-math.ts y tax-math.ts reales).
void main() {
  final v = jsonDecode(File('test/fixtures/tools_vectors.json').readAsStringSync()) as Map<String, dynamic>;
  double d(Object? x) => (x as num).toDouble();

  test('interés compuesto igual que la web', () {
    for (final c in v['compound'] as List) {
      final i = c['i'] as Map, o = c['o'] as Map;
      final r = compoundGrowth(initial: d(i['initial']), monthly: d(i['monthly']), annualRate: d(i['annualRate']), years: d(i['years']));
      expect(r.rows.length, (o['rows'] as List).length);
      for (var k = 0; k < r.rows.length; k++) {
        final w = (o['rows'] as List)[k] as Map;
        expect(r.rows[k].year, w['year']);
        expect(r.rows[k].balance, closeTo(d(w['balance']), 1e-9));
        expect(r.rows[k].interest, closeTo(d(w['interest']), 1e-9));
        expect(r.rows[k].contributed, closeTo(d(w['contributed']), 1e-9));
      }
      expect(r.effectiveRate, closeTo(d(o['effectiveRate']), 1e-12));
    }
  });

  test('hipoteca (con y sin subsidio) igual que la web', () {
    for (final c in v['mortgage'] as List) {
      final i = c['i'] as Map, o = c['o'] as Map;
      final r = mortgage(price: d(i['price']), downPayment: d(i['downPayment']), annualRate: d(i['annualRate']), years: d(i['years']), subsidyPoints: d(i['subsidyPoints']), subsidyYears: d(i['subsidyYears']));
      expect(r.loan, d(o['loan']));
      expect(r.firstPayment, d(o['firstPayment']));
      expect(r.laterPayment, o['laterPayment'] == null ? isNull : d(o['laterPayment']));
      expect(r.totalInterest, closeTo(d(o['totalInterest']), 0.011));
      expect(r.totalPaid, closeTo(d(o['totalPaid']), 0.011));
      final y = o['yearly'] as List;
      expect(r.yearly.length, y.length);
      expect(r.yearly.last.balance, d((y.last as Map)['balance']));
    }
  });

  test('tarjeta de crédito: mínimo, pago fijo y "nunca terminas"', () {
    for (final c in v['card'] as List) {
      final i = c['i'] as Map, o = c['o'] as Map;
      final r = cardPayoff(balance: d(i['balance']), annualRate: d(i['annualRate']), fixedPayment: i['fixedPayment'] == null ? null : d(i['fixedPayment']), minimumPct: d(i['minimumPct']), minimumFloor: d(i['minimumFloor']));
      expect(r.months, o['months']);
      expect(r.never, o['never']);
      expect(r.totalInterest, closeTo(d(o['totalInterest']), 0.011));
      expect(r.totalPaid, closeTo(d(o['totalPaid']), 0.011));
    }
  });

  test('débito y débito vs crédito', () {
    final c = (v['debit'] as List).single as Map;
    final i = c['i'] as Map, o = c['o'] as Map;
    final r = debitAnnualCost(annualFees: d(i['annualFees']), otherAtmPerMonth: d(i['otherAtmPerMonth']), otherAtmFee: d(i['otherAtmFee']), extraTellerPerMonth: d(i['extraTellerPerMonth']), tellerFee: d(i['tellerFee']), annualRate: d(i['annualRate']), averageBalance: d(i['averageBalance']));
    expect([r.fees, r.interestEarned, r.net], [d(o['fees']), d(o['interestEarned']), d(o['net'])]);
    final p = (v['vs'] as List).single as Map;
    final pi = p['i'] as Map;
    final opts = debitVsCredit(amount: d(pi['amount']), cashbackPct: d(pi['cashbackPct']), annualRate: d(pi['annualRate']), months: (pi['months'] as num).toInt());
    final w = p['o'] as List;
    for (var k = 0; k < 3; k++) {
      expect(opts[k].key, (w[k] as Map)['key']);
      expect(opts[k].netCost, d((w[k] as Map)['netCost']));
      expect(opts[k].interest, d((w[k] as Map)['interest']));
      expect(opts[k].cashback, d((w[k] as Map)['cashback']));
    }
  });

  test('impuestos de Panamá: desglose mensual y quincenal igual que la web', () {
    for (final c in v['salary'] as List) {
      final o = c['o'] as Map, b = c['b'] as Map;
      final s = salaryBreakdown(d(c['g']));
      expect([s.socialSecurity, s.educationInsurance, s.incomeTax, s.totalDeductions, s.net], [d(o['socialSecurity']), d(o['educationInsurance']), d(o['incomeTax']), d(o['totalDeductions']), d(o['net'])], reason: '${c['g']}');
      final q = toBiweekly(s);
      expect([q.gross, q.net, q.incomeTax], [d(b['gross']), d(b['net']), d(b['incomeTax'])]);
    }
  });

  test('tabla de salarios: filas, orden y corte a 200', () {
    for (final c in v['table'] as List) {
      final i = c['i'] as Map, o = c['o'] as Map;
      final t = salaryTable(d(i['from']), d(i['to']), d(i['step']));
      final rows = o['rows'] as List;
      expect(t.rows.length, rows.length);
      expect(t.truncated, o['truncated']);
      expect(t.rows.last.gross, d((rows.last as Map)['gross']));
      expect(t.rows.last.net, d((rows.last as Map)['net']));
    }
    expect(salaryTable(10, 5, 1).rows, isEmpty);
    expect(salaryTable(0, 100, 0).rows, isEmpty);
  });
}
