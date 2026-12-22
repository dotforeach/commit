import 'package:intl/intl.dart';

import '../core/money/decimal.dart';
import 'models.dart';

enum PlanPeriod { week, month, quarter, year }

String _iso(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

String todayIso([DateTime? now]) => _iso(now ?? DateTime.now());

/// Rango de fechas (inclusivo) de un período, desplazado `offset` períodos desde `anchor`.
class DateRange {
  const DateRange(this.start, this.end);
  final DateTime start;
  final DateTime end;

  /// Las fechas son "YYYY-MM-DD": comparar como texto equivale a compararlas como fechas.
  bool contains(String isoDate) => isoDate.compareTo(_iso(start)) >= 0 && isoDate.compareTo(_iso(end)) <= 0;

  static DateRange of(PlanPeriod period, {DateTime? anchor, int offset = 0}) {
    final now = anchor ?? DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    switch (period) {
      case PlanPeriod.week:
        final monday = today.subtract(Duration(days: today.weekday - 1)).add(Duration(days: 7 * offset));
        return DateRange(monday, DateTime(monday.year, monday.month, monday.day + 6));
      case PlanPeriod.month:
        final first = DateTime(today.year, today.month + offset, 1);
        return DateRange(first, DateTime(first.year, first.month + 1, 0));
      case PlanPeriod.quarter:
        final q = (today.month - 1) ~/ 3;
        final first = DateTime(today.year, q * 3 + 1 + 3 * offset, 1);
        return DateRange(first, DateTime(first.year, first.month + 3, 0));
      case PlanPeriod.year:
        return DateRange(DateTime(today.year + offset, 1, 1), DateTime(today.year + offset, 12, 31));
    }
  }

  String label(PlanPeriod period) {
    String cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
    switch (period) {
      case PlanPeriod.week:
        final f = DateFormat('d MMM', 'es');
        return '${f.format(start)} – ${f.format(end)}';
      case PlanPeriod.month:
        return cap(DateFormat('MMMM y', 'es').format(start));
      case PlanPeriod.quarter:
        return 'T${(start.month - 1) ~/ 3 + 1} ${start.year}';
      case PlanPeriod.year:
        return '${start.year}';
    }
  }
}

class CategoryTotal {
  const CategoryTotal(this.categoryId, this.total);
  final String? categoryId;
  final String total;
}

class PeriodSummary {
  const PeriodSummary({required this.income, required this.expense, required this.incomeByCategory, required this.expenseByCategory, this.borrowed = '0'});
  final String income;
  final String expense;
  final List<CategoryTotal> incomeByCategory;
  final List<CategoryTotal> expenseByCategory;
  /// Dinero recibido por deudas en el período: no es ingreso, pero está disponible.
  final String borrowed;
  String get available => addDecimals([subDecimals(income, expense), borrowed]);
}

/// Ingresos, gastos y préstamos recibidos del período en la moneda base del hogar (transferencias y
/// ajustes no cuentan como ingreso ni gasto;
/// los de otras monedas se convierten con [convert]; sin cotización se dejan fuera).
PeriodSummary summarize(List<Transaction> txs, DateRange range, String Function(String accountId) currencyOf, String baseCurrency, {String? Function(String amount, String from, String to)? convert}) {
  final inc = <String?, List<String>>{};
  final exp = <String?, List<String>>{};
  final borrowed = <String>[];
  for (final t in txs) {
    final isLoan = t.loanDebtId != null;
    if (!isLoan && t.type != TxType.income && t.type != TxType.expense) continue;
    if (!range.contains(t.date)) continue;
    final from = currencyOf(t.accountId);
    final amount = from == baseCurrency ? t.amount : (convert == null ? null : convert(t.amount, from, baseCurrency));
    if (amount == null) continue; // sin cotización: no se suma
    if (isLoan) {
      borrowed.add(amount);
      continue;
    }
    ((t.type == TxType.income) ? inc : exp).putIfAbsent(t.categoryId, () => []).add(amount);
  }
  List<CategoryTotal> pack(Map<String?, List<String>> m) =>
      [for (final e in m.entries) CategoryTotal(e.key, addDecimals(e.value))]..sort((a, b) => compareDecimals(b.total, a.total));
  final incomeBy = pack(inc);
  final expenseBy = pack(exp);
  return PeriodSummary(
    income: addDecimals([for (final c in incomeBy) c.total]),
    expense: addDecimals([for (final c in expenseBy) c.total]),
    incomeByCategory: incomeBy,
    expenseByCategory: expenseBy,
    borrowed: addDecimals(borrowed),
  );
}
