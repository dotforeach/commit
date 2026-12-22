import 'package:commit_mobile/data/business.dart';
import 'package:commit_mobile/features/business/business_screen.dart';
import 'package:commit_mobile/state/data.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

BizDoc _doc(String kind, String status, int? number) => BizDoc(
      id: 'd$number$kind', kind: kind, status: status, number: number, issueDate: '2026-12-01', dueDate: null, currency: 'USD', clientId: null, revision: '1',
      issuer: const Party(name: 'Estudio Emi'), client: const Party(name: 'Cliente Uno'),
      items: const [DocItem(description: 'Logo', quantity: '2', unitPrice: '150', taxPct: '7')], notes: '', terms: '', paidAt: null,
    );

Widget _app(Business b) => ProviderScope(
      overrides: [businessProvider.overrideWith((ref) async => b), moneyProvider.overrideWithValue(const MoneyFormatter({})), repositoryProvider.overrideWithValue(null)],
      child: MaterialApp(theme: ThemeData(useMaterial3: true), home: const BusinessScreen()),
    );

void main() {
  testWidgets('sin perfil: invita a activar Negocio y avisa que no es fiscal', (tester) async {
    await tester.pumpWidget(_app(const Business(entitled: false, issuer: null, clients: [], documents: [])));
    await tester.pumpAndSettle();
    expect(find.text('Activa Negocio'), findsOneWidget);
    expect(find.textContaining('plan Emprendedor'), findsOneWidget);
    expect(find.textContaining('no son facturas fiscales'), findsOneWidget);
  });

  testWidgets('con perfil: documentos, estado y por cobrar', (tester) async {
    final b = Business(
      entitled: true,
      issuer: const Issuer(id: 'i', revision: '1', name: 'Estudio Emi'),
      clients: const [],
      documents: [_doc('INVOICE', 'SENT', 12), _doc('QUOTE', 'DRAFT', null)],
    );
    await tester.pumpWidget(_app(b));
    await tester.pumpAndSettle();
    expect(find.text('Documento de cobro 0012'), findsOneWidget);
    expect(find.text('Cotización'), findsWidgets); // el borrador no tiene número
    expect(find.text('Emitido'), findsOneWidget);
    expect(find.text('Borrador'), findsOneWidget);
    expect(find.textContaining('321.00'), findsWidgets); // por cobrar y total de la fila
    expect(find.text('Por cobrar'), findsOneWidget);
  });

  testWidgets('sin plan vigente: se ve todo, no se puede crear', (tester) async {
    final b = Business(entitled: false, issuer: const Issuer(id: 'i', revision: '1', name: 'Estudio Emi'), clients: const [], documents: [_doc('INVOICE', 'SENT', 1)]);
    await tester.pumpWidget(_app(b));
    await tester.pumpAndSettle();
    expect(find.textContaining('no está vigente'), findsOneWidget);
    expect(find.text('Documento de cobro'), findsNothing); // sin botón de nuevo documento
  });
}
