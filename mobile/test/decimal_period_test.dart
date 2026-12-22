import 'package:commit_mobile/core/money/decimal.dart';
import 'package:commit_mobile/data/models.dart';
import 'package:commit_mobile/features/debts/debt_sheets.dart' show percentToFraction, fractionToPercent;
import 'package:commit_mobile/data/period.dart';
import 'package:flutter_test/flutter_test.dart';

Transaction tx(String id, TxType type, String amount, String date, {String account = 'a1', String? cat, String? group}) =>
    Transaction(id: id, accountId: account, categoryId: cat, type: type, date: date, amount: amount, description: '', revision: '1', transferGroupId: group);

void main() {
  group('decimal', () {
    test('suma exacta sin errores de coma flotante', () {
      expect(addDecimals(['0.1', '0.2']), '0.3');
      expect(subDecimals('1850', '20.83'), '1829.17');
      expect(negateDecimal('5.5'), '-5.5');
      expect(compareDecimals('10', '9.9999'), 1);
    });

    test('interpreta montos escritos a la panameña', () {
      expect(parseDecimalInput('1,234.56'), '1234.56');
      expect(parseDecimalInput('1.234,56'), '1234.56');
      expect(parseDecimalInput('12,5'), '12.5');
      expect(parseDecimalInput('1,500'), '1500');
      expect(parseDecimalInput('abc'), isNull);
      expect(parseDecimalInput(''), isNull);
    });

    test('formatea con símbolo, miles y redondeo', () {
      const usd = Currency(code: 'USD', symbol: r'$', decimals: 2);
      const pab = Currency(code: 'PAB', symbol: 'B/.', decimals: 2);
      expect(formatMoney('1850', pab), 'B/. 1,850.00');
      expect(formatMoney('-20.5', usd), r'-$20.50');
      expect(formatMoney('20.49', usd, roundToInteger: true), r'$20');
      expect(formatMoney('20.5', usd, roundToInteger: true), r'$21');
    });
  });

  group('períodos y resumen', () {
    final anchor = DateTime(2026, 12, 21); // lunes
    test('semana, mes, trimestre y año', () {
      final w = DateRange.of(PlanPeriod.week, anchor: anchor);
      expect(w.contains('2026-12-21'), isTrue);
      expect(w.contains('2026-12-27'), isTrue);
      expect(w.contains('2026-12-28'), isFalse);
      final m = DateRange.of(PlanPeriod.month, anchor: anchor);
      expect(m.contains('2026-12-01') && m.contains('2026-12-31'), isTrue);
      expect(m.contains('2027-01-01'), isFalse);
      final q = DateRange.of(PlanPeriod.quarter, anchor: anchor);
      expect(q.contains('2026-10-01') && q.contains('2026-12-31'), isTrue);
      expect(q.contains('2026-09-30'), isFalse);
      final prevMonth = DateRange.of(PlanPeriod.month, anchor: anchor, offset: -1);
      expect(prevMonth.contains('2026-11-15'), isTrue);
      final prevYear = DateRange.of(PlanPeriod.year, anchor: anchor, offset: -1);
      expect(prevYear.contains('2025-06-01'), isTrue);
    });

    test('resumen: ingresos, gastos y disponible; ignora transferencias y otras monedas', () {
      final txs = [
        tx('1', TxType.income, '1850', '2026-12-05', cat: 'salary'),
        tx('2', TxType.expense, '20.83', '2026-12-10', cat: 'insurance'),
        tx('3', TxType.expense, '99', '2026-12-11', account: 'eur', cat: 'insurance'),
        tx('4', TxType.transferOut, '500', '2026-12-12', group: 'g'),
        tx('5', TxType.expense, '7', '2026-11-30', cat: 'insurance'),
      ];
      final s = summarize(txs, DateRange.of(PlanPeriod.month, anchor: anchor), (id) => id == 'eur' ? 'EUR' : 'PAB', 'PAB');
      expect(s.income, '1850');
      expect(s.expense, '20.83');
      expect(s.available, '1829.17');
      expect(s.expenseByCategory.single.categoryId, 'insurance');
    });

    test('lo prestado no es ingreso, pero queda disponible', () {
      const loan = Transaction(id: 'l', accountId: 'a', categoryId: null, type: TxType.adjustmentIn, date: '2026-12-10', amount: '500', description: 'Préstamo', revision: '1', loanDebtId: 'd');
      final s = summarize([loan, tx('e', TxType.expense, '80', '2026-12-11')], DateRange.of(PlanPeriod.month, anchor: anchor), (_) => 'PAB', 'PAB');
      expect((s.income, s.expense, s.borrowed, s.available), ('0', '80', '500', '420'));
    });
  });

  group('saldos y libro', () {
    const cash = Account(id: 'a1', type: AccountType.cash, currency: 'USD', name: 'Efectivo', initialBalance: '100', archived: false, includeInNetWorth: true);
    const card = Account(id: 'c1', type: AccountType.creditCard, currency: 'USD', name: 'Visa', initialBalance: '300', archived: false, includeInNetWorth: true);

    test('saldo = inicial + entradas − salidas; en tarjetas se resta de la deuda', () {
      final b = computeBalances([cash, card], [
        tx('1', TxType.income, '50', '2026-12-01'),
        tx('2', TxType.expense, '30', '2026-12-02'),
        tx('3', TxType.income, '100', '2026-12-03', account: 'c1'), // pago a la tarjeta
      ]);
      expect(b['a1'], '120');
      expect(b['c1'], '200');
    });

    test('las dos patas de una transferencia son una sola entrada', () {
      final ledger = buildLedger([
        tx('o', TxType.transferOut, '10', '2026-12-03', group: 'g'),
        tx('i', TxType.transferIn, '10', '2026-12-03', account: 'a2', group: 'g'),
        tx('x', TxType.expense, '5', '2026-12-04'),
      ]);
      expect(ledger.length, 2);
      expect(ledger.first.date, '2026-12-04');
      expect(ledger.last.isTransfer, isTrue);
    });
  });

  test('saldo de una deuda = original − capital pagado', () {
    const d = Debt(id: 'd', name: 'Auto', kind: 'CAR_LOAN', currency: 'USD', status: 'ACTIVE', originalAmount: '10000', payments: [
      DebtPayment(id: 'p1', date: '2026-01-01', amount: '300', principalPart: '250'),
      DebtPayment(id: 'p2', date: '2026-02-01', amount: '300'),
    ]);
    expect(d.balance, '9450');
  });

  test('tasa anual: porcentaje ↔ fracción exacta', () {
    expect(percentToFraction('12.5'), '0.125');
    expect(percentToFraction('60'), '0.6');
    expect(percentToFraction('100'), '1');
    expect(percentToFraction('0.5'), '0.005');
    expect(percentToFraction('7,25'), '0.0725');
    expect(percentToFraction('-3'), isNull);
    expect(fractionToPercent('0.125'), '12.5');
    expect(fractionToPercent(null), '');
  });
}
