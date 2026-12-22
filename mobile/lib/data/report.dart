/// Resumen legible (Excel, PDF) a partir del respaldo descifrado. Equivale a `features/data/report.ts`.
library;

class ReportRow {
  const ReportRow({required this.date, required this.type, required this.account, required this.category, required this.description, required this.amount, required this.currency});
  final String date, type, account, category, description, currency;
  final double amount;
}

class CategorySlice {
  const CategorySlice(this.label, this.value, this.share);
  final String label;
  final double value, share;
}

class Report {
  const Report({required this.baseCurrency, required this.exportedAt, required this.from, required this.to, required this.accounts, required this.rows, required this.income, required this.expense, required this.byCategory, required this.counts});
  final String baseCurrency, exportedAt;
  final String? from, to;
  final List<({String name, String type, String currency})> accounts;
  final List<ReportRow> rows;
  final double income, expense;
  final List<CategorySlice> byCategory;
  final List<({String table, int count})> counts;
}

String _s(Object? v) => v is String ? v : '';
double _n(Object? v) => double.tryParse('${v ?? ''}') ?? 0;
Map _data(Object? row) => (row is Map ? row['data'] : null) as Map? ?? const {};

Report buildReport(Map<String, dynamic> backup, {String uncategorized = 'Sin categoría', String other = 'Otras', int maxSlices = 6}) {
  final tables = (backup['tables'] as Map).cast<String, dynamic>();
  List<Map> list(String t) => ((tables[t] as List?) ?? const []).cast<Map>();
  final baseCurrency = backup['baseCurrency'] as String;
  final accounts = {for (final a in list('accounts')) a['id'] as String: (name: _s(_data(a)['name']), type: _s(a['type']), currency: _s(a['currency']))};
  final categories = {for (final c in list('categories')) c['id'] as String: _s(_data(c)['name'])};
  final rows = [
    for (final t in list('transactions'))
      ReportRow(
        date: _s(t['date']).length >= 10 ? _s(t['date']).substring(0, 10) : _s(t['date']),
        type: _s(t['type']),
        account: accounts[t['accountId']]?.name ?? '',
        category: categories[t['categoryId']] ?? '',
        description: _s(_data(t)['description']),
        amount: _n(_data(t)['amount']),
        currency: accounts[t['accountId']]?.currency ?? baseCurrency,
      ),
  ]..sort((a, b) => b.date.compareTo(a.date));
  final inBase = rows.where((r) => r.currency == baseCurrency).toList();
  final spend = <String, double>{};
  for (final r in inBase.where((r) => r.type == 'EXPENSE')) {
    final k = r.category.isEmpty ? uncategorized : r.category;
    spend[k] = (spend[k] ?? 0) + r.amount;
  }
  final sorted = spend.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  final total = sorted.fold<double>(0, (s, e) => s + e.value);
  final slices = <CategorySlice>[];
  var rest = 0.0;
  for (var i = 0; i < sorted.length; i++) {
    if (i < maxSlices - 1 || sorted.length == maxSlices) {
      slices.add(CategorySlice(sorted[i].key, sorted[i].value, total == 0 ? 0 : sorted[i].value / total));
    } else {
      rest += sorted[i].value;
    }
  }
  if (rest > 0) slices.add(CategorySlice(other, rest, rest / total));
  final dates = rows.map((r) => r.date).where((d) => d.isNotEmpty).toList()..sort();
  return Report(
    baseCurrency: baseCurrency,
    exportedAt: backup['exportedAt'] as String,
    from: dates.isEmpty ? null : dates.first,
    to: dates.isEmpty ? null : dates.last,
    accounts: accounts.values.toList(),
    rows: rows,
    income: inBase.where((r) => r.type == 'INCOME').fold(0, (s, r) => s + r.amount),
    expense: inBase.where((r) => r.type == 'EXPENSE').fold(0, (s, r) => s + r.amount),
    byCategory: slices,
    counts: [for (final e in tables.entries) if ((e.value as List).isNotEmpty) (table: e.key, count: (e.value as List).length)],
  );
}
