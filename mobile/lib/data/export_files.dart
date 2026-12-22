import 'dart:convert';
import 'dart:typed_data';

import 'package:excel/excel.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'report.dart';

String _money(double n, String currency) {
  final fixed = n.abs().toStringAsFixed(2);
  final parts = fixed.split('.');
  final int = parts[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
  return '${n < 0 ? '-' : ''}$currency $int.${parts[1]}';
}

const _colTypes = {'INCOME': 'Ingreso', 'EXPENSE': 'Gasto', 'TRANSFER_OUT': 'Transferencia (sale)', 'TRANSFER_IN': 'Transferencia (entra)'};

/// Excel: Resumen, Movimientos, Cuentas y una hoja por tabla con todos sus campos.
Uint8List xlsxFile(Map<String, dynamic> backup, Report r) {
  final book = Excel.createExcel();
  final bold = CellStyle(bold: true);
  void put(Sheet s, List<List<Object?>> rows, {int boldRows = 0, Set<int> boldAt = const {}}) {
    for (var i = 0; i < rows.length; i++) {
      for (var j = 0; j < rows[i].length; j++) {
        final v = rows[i][j];
        final cell = s.cell(CellIndex.indexByColumnRow(columnIndex: j, rowIndex: i));
        cell.value = switch (v) { null => null, int n => IntCellValue(n), double d => DoubleCellValue(d), bool b => BoolCellValue(b), _ => TextCellValue('$v') };
        if (i < boldRows || boldAt.contains(i)) cell.cellStyle = bold;
      }
    }
  }

  final summary = book['Resumen'];
  put(
    summary,
    [
      ['Informe de Commit'],
      ['Generado', r.exportedAt],
      ['Período', r.from != null && r.to != null ? '${r.from} – ${r.to}' : '—'],
      ['Ingresos (${r.baseCurrency})', r.income],
      ['Gastos (${r.baseCurrency})', r.expense],
      ['Balance (${r.baseCurrency})', r.income - r.expense],
      [],
      ['Gastos por categoría'],
      for (final s in r.byCategory) [s.label, s.value, '${(s.share * 1000).round() / 10} %'],
      [],
      ['Registros'],
      for (final c in r.counts) [c.table, c.count],
    ],
    boldAt: {0, 7},
  );
  put(book['Movimientos'], [
    ['Fecha', 'Tipo', 'Cuenta', 'Categoría', 'Descripción', 'Monto', 'Moneda'],
    for (final x in r.rows) [x.date, _colTypes[x.type] ?? x.type, x.account, x.category, x.description, x.amount, x.currency],
  ], boldRows: 1);
  put(book['Cuentas'], [
    ['Nombre', 'Tipo', 'Moneda'],
    for (final a in r.accounts) [a.name, a.type, a.currency],
  ], boldRows: 1);
  // Todas las tablas, con todos sus campos (para quien quiera el detalle completo)
  for (final e in (backup['tables'] as Map).entries) {
    final rows = (e.value as List).cast<Map>();
    if (rows.isEmpty || ['Resumen', 'Movimientos', 'Cuentas'].contains(e.key)) continue;
    Object? plain(Object? v) => v == null || v is num || v is bool || v is String ? v : jsonEncode(v);
    final flat = [
      for (final row in rows)
        {for (final f in row.entries) if (f.key == 'data' && f.value is Map) ...{for (final d in (f.value as Map).entries) 'data.${d.key}': plain(d.value)} else f.key as String: plain(f.value)},
    ];
    final cols = {for (final f in flat) ...f.keys}.toList();
    final name = '${e.key}'.length > 31 ? '${e.key}'.substring(0, 31) : '${e.key}';
    put(book[name], [cols, for (final f in flat) [for (final c in cols) f[c]]], boldRows: 1);
  }
  book.delete('Sheet1');
  return Uint8List.fromList(book.encode()!);
}

const _pieColors = [PdfColor.fromInt(0xFF2563EB), PdfColor.fromInt(0xFFEA580C), PdfColor.fromInt(0xFF16A34A), PdfColor.fromInt(0xFF9333EA), PdfColor.fromInt(0xFFDB2777), PdfColor.fromInt(0xFF0891B2)];
const _otherColor = PdfColor.fromInt(0xFF9CA3AF);

/// PDF: totales, gastos por categoría (con monto y porcentaje) y movimientos.
Future<Uint8List> pdfFile(Report r) async {
  final doc = pw.Document();
  final head = pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 12);
  final small = const pw.TextStyle(fontSize: 9, color: PdfColors.grey700);
  pw.Widget total(String label, double v) => pw.Expanded(child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [pw.Text(label, style: small), pw.Text(_money(v, r.baseCurrency), style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 14))]));
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      footer: (c) => pw.Text('Informe generado en el teléfono; no pasó por ningún servidor · ${c.pageNumber}/${c.pagesCount}', style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
      build: (c) => [
        pw.Text('Informe de Commit', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 18)),
        pw.Text('Generado: ${r.exportedAt.substring(0, 16).replaceFirst('T', ' ')} UTC', style: small),
        if (r.from != null && r.to != null) pw.Text('Período: ${r.from} a ${r.to}', style: small),
        pw.SizedBox(height: 14),
        pw.Row(children: [total('Ingresos', r.income), total('Gastos', r.expense), total('Balance', r.income - r.expense)]),
        pw.SizedBox(height: 18),
        pw.Text('Gastos por categoría', style: head),
        pw.SizedBox(height: 6),
        if (r.byCategory.isEmpty) pw.Text('Sin gastos en el período.', style: small),
        for (var i = 0; i < r.byCategory.length; i++)
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 2),
            child: pw.Row(children: [
              pw.Container(width: 9, height: 9, color: i == r.byCategory.length - 1 && r.byCategory[i].label == 'Otras' ? _otherColor : _pieColors[i % _pieColors.length]),
              pw.SizedBox(width: 8),
              pw.Expanded(child: pw.Text(r.byCategory[i].label, style: const pw.TextStyle(fontSize: 10))),
              pw.Text('${_money(r.byCategory[i].value, r.baseCurrency)} · ${(r.byCategory[i].share * 1000).round() / 10} %', style: small),
            ]),
          ),
        pw.SizedBox(height: 16),
        pw.Text('Cuentas', style: head),
        pw.SizedBox(height: 6),
        pw.TableHelper.fromTextArray(headers: ['Nombre', 'Tipo', 'Moneda'], data: [for (final a in r.accounts) [a.name, a.type, a.currency]], cellStyle: const pw.TextStyle(fontSize: 9), headerStyle: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColors.white), headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF005CBB))),
        pw.SizedBox(height: 16),
        pw.Text('Movimientos', style: head),
        pw.SizedBox(height: 6),
        pw.TableHelper.fromTextArray(
          headers: ['Fecha', 'Cuenta', 'Categoría', 'Descripción', 'Monto'],
          data: [for (final x in r.rows) [x.date, x.account, x.category, x.description, _money(x.type == 'INCOME' || x.type == 'TRANSFER_IN' ? x.amount : -x.amount, x.currency)]],
          cellStyle: const pw.TextStyle(fontSize: 8),
          headerStyle: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.white),
          headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFF005CBB)),
          cellAlignments: {4: pw.Alignment.centerRight},
        ),
      ],
    ),
  );
  return doc.save();
}
