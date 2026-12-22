import 'package:commit_mobile/core/money/converter.dart';
import 'package:commit_mobile/data/investments.dart';
import 'package:flutter_test/flutter_test.dart';

Trade tr(String type, String date, String q, String p, {String fees = '0', String asset = 'a'}) => Trade(id: '$type$date', accountId: 'x', assetId: asset, type: type, date: date, quantity: q, unitPrice: p, fees: fees);

void main() {
  test('plazo fijo: interés simple sobre TNA, base 365', () {
    final p = depositProjection(10000, 0.365, '2026-01-01', '2026-01-31', '2026-01-10');
    expect(p.days, 30);
    expect(p.interest, 300);
    expect(p.total, 10300);
    expect(p.daysLeft, 21);
    expect(p.matured, false);
    expect(depositProjection(100, 0.1, '2026-01-01', '2026-02-01', '2026-03-01').matured, true);
  });

  test('tenencias por costo promedio, ventas y rentas', () {
    final h = computeHoldings([
      tr('BUY', '2026-01-01', '10', '100', fees: '10'),
      tr('BUY', '2026-01-02', '10', '120'),
      tr('SELL', '2026-01-03', '5', '150', fees: '5'),
      tr('DIVIDEND', '2026-01-04', '1', '20'),
    ], (_) => 130).single;
    expect(h.quantity, 15);
    // costo 1010+1200=2210, promedio 110.5; vende 5 → costo restante 1657.5
    expect(h.costBasis, 1657.5);
    expect(h.realized, 5 * 150 - 5 - 110.5 * 5);
    expect(h.income, 20);
    expect(h.marketValue, 1950);
    expect(h.unrealized, 292.5);
  });

  test('efectivo de una operación', () {
    expect(cashAmount('BUY', 2, 10, 1), 21);
    expect(cashAmount('SELL', 2, 10, 1), 19);
    expect(cashAmount('FEE', 1, 5, 0), 5);
  });

  test('patrimonio: convierte, resta pasivos y avisa lo que no tiene cotización', () {
    final conv = Converter([const Quote(base: 'USD', quote: 'EUR', rateType: 'x', rate: 0.5, date: '2026-01-01', manual: false)]);
    final n = computeNetWorth(const [
      NetWorthItem('account', 'Caja', 'PAB', 1000),
      NetWorthItem('account', 'Euros', 'EUR', 100),
      NetWorthItem('debt', 'Préstamo', 'USD', -300),
      NetWorthItem('investment', 'X', 'JPY', 50),
    ], 'USD', conv);
    expect(n.assets, 1200);
    expect(n.liabilities, 300);
    expect(n.total, 900);
    expect(n.missing, ['X (JPY)']);
  });
}
