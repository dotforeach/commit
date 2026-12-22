import 'package:commit_mobile/data/export_files.dart';
import 'package:commit_mobile/data/report.dart';
import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final backup = {
    'format': 'commit-backup',
    'exportedAt': '2026-12-22T10:00:00.000Z',
    'baseCurrency': 'USD',
    'tables': {
      'accounts': [{'id': 'a1', 'type': 'CHECKING', 'currency': 'USD', 'data': {'name': 'Banco'}}],
      'categories': [{'id': 'c1', 'data': {'name': 'Súper'}}, {'id': 'c2', 'data': {'name': 'Café'}}],
      'transactions': [
        {'id': 't1', 'accountId': 'a1', 'categoryId': 'c1', 'type': 'EXPENSE', 'date': '2026-12-01', 'data': {'amount': '30.5', 'description': 'Compra'}},
        {'id': 't2', 'accountId': 'a1', 'categoryId': 'c2', 'type': 'EXPENSE', 'date': '2026-12-02', 'data': {'amount': '10', 'description': 'ñandú'}},
        {'id': 't3', 'accountId': 'a1', 'categoryId': null, 'type': 'INCOME', 'date': '2026-12-03', 'data': {'amount': '1000', 'description': 'Sueldo'}},
      ],
    },
  };

  test('informe: totales, categorías y orden por fecha', () {
    final r = buildReport(backup);
    expect(r.income, 1000);
    expect(r.expense, 40.5);
    expect(r.rows.first.date, '2026-12-03');
    expect(r.byCategory.first.label, 'Súper');
    expect(r.byCategory.fold<double>(0, (s, e) => s + e.share), closeTo(1, 1e-9));
    expect(r.from, '2026-12-01');
  });

  test('Excel y PDF se generan y se pueden volver a abrir', () async {
    final r = buildReport(backup);
    final x = xlsxFile(backup, r);
    final book = Excel.decodeBytes(x);
    expect(book.tables.keys, containsAll(['Resumen', 'Movimientos', 'Cuentas', 'transactions']));
    expect(book['Movimientos'].maxRows, 4);
    final pdf = await pdfFile(r);
    expect(String.fromCharCodes(pdf.sublist(0, 5)), '%PDF-');
  });
}
