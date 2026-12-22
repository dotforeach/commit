import 'package:commit_mobile/features/progress/progress_engine.dart';
import 'package:flutter_test/flutter_test.dart';

FinanceSnapshot snap({double income = 1000, double expenses = 800, double saved = 0, bool goal = false, double debts = 0, int high = 0, int? items, int over = 0, int months = 3}) => FinanceSnapshot(
      avgIncome: income, avgExpenses: expenses, emergencySaved: saved, hasEmergencyGoal: goal, monthlyDebtPayments: debts, highRateDebts: high,
      budgetItems: items, budgetOver: over, monthsRecorded: months, accounts: 1, transactions: 10, hasIncomeSource: true, liquidCash: 0,
    );

void main() {
  test('puntaje: ahorrar 20%, 6 meses de fondo, sin deudas y presupuesto cumplido = 100', () {
    final s = snap(income: 1000, expenses: 800, saved: 4800, goal: true, items: 4);
    expect(healthScore(s).score, 100);
  });

  test('puntaje: sin datos da 25 por no tener deudas', () {
    expect(healthScore(snap(income: 0, expenses: 0, months: 0)).score, 25);
  });

  test('cuotas de 50% del ingreso o más no suman', () {
    final c = healthScore(snap(debts: 500)).components.firstWhere((c) => c.key == 'debt');
    expect(c.points, 0);
  });

  test('niveles y consejos', () {
    final s = snap(high: 1);
    expect(levels(s).current, 1); // falta presupuesto
    expect(tips(s).first.key, 'debt.avalanche');
    expect(lastFullMonths('2026-01-15'), ['2025-12', '2025-11', '2025-10']);
    expect(frenchPayment(1200, 0, 12), 100);
  });
}
