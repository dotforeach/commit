import 'package:commit_mobile/data/business.dart';
import 'package:commit_mobile/data/business_pdf.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const doc = BizDoc(
    id: 'd', kind: 'INVOICE', status: 'SENT', number: 1, issueDate: '2026-12-01', dueDate: '2026-12-31', currency: 'USD', clientId: null, revision: '1',
    issuer: Party(name: 'Estudio Emi', taxId: '8-000-000'), client: Party(name: 'Cliente Uno'),
    items: [DocItem(description: 'Logo', quantity: '2', unitPrice: '150', taxPct: '7')], notes: 'Gracias', terms: 'Pago a 30 días', paidAt: null,
  );

  test('cada plantilla genera su propio PDF', () async {
    final sizes = <int>{};
    for (final template in PdfTemplate.values) {
      final bytes = await businessPdf(doc, (a) => '\$$a', template: template);
      expect(String.fromCharCodes(bytes.take(4)), '%PDF');
      sizes.add(bytes.length);
    }
    expect(sizes.length, PdfTemplate.values.length);
  });

  test('cada color cambia el PDF', () async {
    final files = <String>{};
    for (final palette in PdfPalette.values) {
      files.add(String.fromCharCodes(await businessPdf(doc, (a) => '\$$a', template: PdfTemplate.modern, palette: palette)));
    }
    expect(files.length, PdfPalette.values.length);
    expect(PdfPalette.byName('otro'), PdfPalette.black);
  });

  test('una plantilla desconocida cae en la clásica', () {
    expect(PdfTemplate.byName('otra'), PdfTemplate.classic);
    expect(PdfTemplate.byName(null), PdfTemplate.classic);
    expect(PdfTemplate.byName('modern'), PdfTemplate.modern);
  });
}
