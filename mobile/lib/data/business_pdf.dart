import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'business.dart';

/// PDF de un documento comercial. `money(amount)` formatea con la moneda del documento.
Future<Uint8List> businessPdf(BizDoc d, String Function(String) money) async {
  final doc = pw.Document(title: d.title, author: d.issuer.name);
  final items = [for (final i in d.items) if (i.filled) i];
  final t = d.totals;
  final rates = taxByRate(items);
  final muted = PdfColor.fromInt(0xFF5C5C66);
  final statusLabel = switch (d.status) { 'VOID' => 'ANULADO', 'PAID' => 'PAGADO', 'DRAFT' => 'BORRADOR', _ => '' };

  String lines(Party p) => [if (p.taxId.isNotEmpty) 'RUC / cédula: ${p.taxId}', if (p.address.isNotEmpty) p.address, [p.phone, p.email].where((x) => x.isNotEmpty).join('  ')].where((x) => x.isNotEmpty).join('\n');

  pw.Widget cell(String s, {bool right = false, bool bold = false}) => pw.Padding(
        padding: const pw.EdgeInsets.symmetric(vertical: 5, horizontal: 3),
        child: pw.Text(s, textAlign: right ? pw.TextAlign.right : pw.TextAlign.left, style: pw.TextStyle(fontSize: 10, fontWeight: bold ? pw.FontWeight.bold : pw.FontWeight.normal)),
      );

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(36),
      footer: (c) => pw.Text('Documento comercial. No es una factura fiscal.', style: pw.TextStyle(fontSize: 8, color: muted)),
      build: (c) => [
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [
          pw.Expanded(
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text(d.title, style: pw.TextStyle(fontSize: 22, fontWeight: pw.FontWeight.bold)),
              if (statusLabel.isNotEmpty) pw.Text(statusLabel, style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: muted)),
              pw.SizedBox(height: 4),
              pw.Text('Fecha: ${d.issueDate}${d.dueDate != null ? '   ${d.isQuote ? 'Válida hasta' : 'Vence'}: ${d.dueDate}' : ''}', style: pw.TextStyle(fontSize: 9, color: muted)),
            ]),
          ),
          pw.Expanded(
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.end, children: [
              pw.Text(d.issuer.name, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
              pw.Text(lines(d.issuer), textAlign: pw.TextAlign.right, style: pw.TextStyle(fontSize: 9, color: muted)),
            ]),
          ),
        ]),
        pw.SizedBox(height: 18),
        pw.Text('Para', style: pw.TextStyle(fontSize: 9, color: muted)),
        pw.Text(d.client.name, style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold)),
        pw.Text(lines(d.client), style: pw.TextStyle(fontSize: 9, color: muted)),
        pw.SizedBox(height: 16),
        pw.Table(
          columnWidths: {0: const pw.FlexColumnWidth(4), 1: const pw.FlexColumnWidth(1), 2: const pw.FlexColumnWidth(1.6), 3: const pw.FlexColumnWidth(1), 4: const pw.FlexColumnWidth(1), 5: const pw.FlexColumnWidth(1.7)},
          border: const pw.TableBorder(horizontalInside: pw.BorderSide(color: PdfColors.grey300, width: .5), bottom: pw.BorderSide(color: PdfColors.grey300, width: .5)),
          children: [
            pw.TableRow(decoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(width: 1.5))), children: [cell('Descripción', bold: true), cell('Cant.', right: true, bold: true), cell('Precio', right: true, bold: true), cell('Desc.', right: true, bold: true), cell('Imp.', right: true, bold: true), cell('Total', right: true, bold: true)]),
            for (final i in items)
              pw.TableRow(children: [cell(i.description), cell(i.quantity, right: true), cell(money(i.unitPrice), right: true), cell('${i.discountPct}%', right: true), cell('${i.taxPct}%', right: true), cell(money(centsToString(lineTotals(i).total)), right: true)]),
          ],
        ),
        pw.SizedBox(height: 10),
        pw.Align(
          alignment: pw.Alignment.centerRight,
          child: pw.SizedBox(
            width: 220,
            child: pw.Column(children: [
              _totalRow('Subtotal', money(t.subtotal)),
              if (t.discount != '0.00') _totalRow('Descuento', '-${money(t.discount)}'),
              for (final r in rates) _totalRow('Impuesto ${r.rate} %', money(r.amount)),
              pw.Divider(thickness: 1.5),
              _totalRow('Total', money(t.total), big: true),
            ]),
          ),
        ),
        if (d.notes.isNotEmpty) pw.Padding(padding: const pw.EdgeInsets.only(top: 16), child: pw.Text(d.notes, style: const pw.TextStyle(fontSize: 10))),
        if (d.terms.isNotEmpty) pw.Padding(padding: const pw.EdgeInsets.only(top: 10), child: pw.Text(d.terms, style: pw.TextStyle(fontSize: 9, color: muted))),
      ],
    ),
  );
  return doc.save();
}

pw.Widget _totalRow(String l, String v, {bool big = false}) {
  final s = pw.TextStyle(fontSize: big ? 13 : 10, fontWeight: big ? pw.FontWeight.bold : pw.FontWeight.normal);
  return pw.Padding(padding: const pw.EdgeInsets.symmetric(vertical: 2), child: pw.Row(mainAxisAlignment: pw.MainAxisAlignment.spaceBetween, children: [pw.Text(l, style: s), pw.Text(v, style: s)]));
}
