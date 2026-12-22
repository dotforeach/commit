// Negocio en la app: descifra lo que guarda la web (mismo AAD y formato) y arma los cuerpos que pide el backend.
// Con CAPTURE_OUT, vuelca los pedidos para validarlos con los esquemas zod REALES (tool/validate_business.mjs).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:commit_mobile/core/api/api_client.dart';
import 'package:commit_mobile/core/api/me.dart';
import 'package:commit_mobile/core/crypto/aead.dart';
import 'package:commit_mobile/core/crypto/b64.dart';
import 'package:commit_mobile/core/crypto/key_vault.dart';
import 'package:commit_mobile/data/business.dart';
import 'package:commit_mobile/data/business_pdf.dart';
import 'package:commit_mobile/data/household_repository.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

final fx = jsonDecode(File('test/fixtures/crypto_fixture.json').readAsStringSync()) as Map<String, dynamic>;
final hid = fx['householdId'] as String;
final hkey = fromBase64(fx['householdKey'] as String);

String sealRow(String table, String id, Object data) => toBase64(encryptPayload(data, hkey, payloadAad(table, id, hid, 1)));
Map<String, dynamic> openRow(String table, String id, String payload) => decryptPayload(fromBase64(payload), hkey, payloadAad(table, id, hid, 1)) as Map<String, dynamic>;

const idIssuer = '0198a1b2-0000-7000-8000-00000000d001';
const idClient = '0198a1b2-0000-7000-8000-00000000d002';
const idDoc = '0198a1b2-0000-7000-8000-00000000d003';

class Fake implements HttpClientAdapter {
  final calls = <Map<String, dynamic>>[];
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    calls.add({'method': o.method, 'path': o.path, 'query': o.queryParameters, 'body': o.data});
    Object res = {};
    if (o.method == 'GET' && o.path.endsWith('/business')) {
      // Tal como lo cifra la web: perfil del negocio, un cliente y un documento emitido
      res = {
        'entitled': true,
        'clients': [
          {'id': idIssuer, 'isIssuer': true, 'keyVersion': 1, 'revision': '3', 'payload': sealRow('business_clients', idIssuer, {'name': 'Estudio Emi', 'taxId': '8-123-456', 'email': 'emi@x.com', 'phone': '', 'address': 'Calle 1', 'notes': '', 'defaultTaxPct': '7', 'defaultTerms': 'Pago en 30 días'})},
          {'id': idClient, 'isIssuer': false, 'keyVersion': 1, 'revision': '4', 'payload': sealRow('business_clients', idClient, {'name': 'Cliente Uno', 'taxId': '', 'email': '', 'phone': '', 'address': '', 'notes': ''})},
        ],
        'documents': [
          {
            'id': idDoc, 'clientId': idClient, 'kind': 'INVOICE', 'status': 'SENT', 'number': 12, 'issueDate': '2026-12-01', 'dueDate': '2026-12-31', 'currency': 'USD', 'keyVersion': 1, 'revision': '9',
            'payload': sealRow('business_documents', idDoc, {
              'issuer': {'name': 'Estudio Emi', 'taxId': '8-123-456', 'email': '', 'phone': '', 'address': 'Calle 1'},
              'client': {'name': 'Cliente Uno', 'taxId': '', 'email': '', 'phone': '', 'address': ''},
              'items': [{'description': 'Diseño de logo', 'quantity': '2', 'unitPrice': '150', 'discountPct': '0', 'taxPct': '7'}],
              'notes': '', 'terms': 'Pago en 30 días', 'paidAt': null, 'transactionId': null,
            }),
          }
        ],
      };
    }
    return ResponseBody.fromString(jsonEncode(res), 200, headers: {Headers.contentTypeHeader: ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  late Fake fake;
  late HouseholdRepository repo;

  setUpAll(() async {
    final wrap = fx['wrap'] as Map<String, dynamic>;
    final me = Me.fromJson({
      'user': {'id': fx['userId'], 'email': 'a@b.c', 'displayName': 'Ana', 'username': null, 'defaultHouseholdId': hid},
      'keys': (fx['me'] as Map)['keys'],
      'households': [
        {
          'id': hid, 'baseCurrency': 'USD', 'isPersonal': true, 'currentKeyVersion': 1, 'payload': '', 'keyVersion': 1, 'role': 'OWNER', 'status': 'ACTIVE',
          'memberKeys': [{'version': 1, 'wrappedKey': null, 'signature': null, 'wrappedKeyPq': wrap['wrappedKeyPq'], 'signaturePq': wrap['signaturePq'], 'wrappedById': fx['userId'], 'wrappedBySigningPublicKey': null}],
        }
      ],
    });
    final vault = KeyVault();
    await vault.unlockWithPassphrase(me, fx['passphrase'] as String);
    fake = Fake();
    repo = HouseholdRepository(api: ApiClient(jar: CookieJar(), dio: Dio(BaseOptions(baseUrl: 'http://fake'))..httpClientAdapter = fake), vault: vault, household: me.households.first);
  });

  tearDownAll(() {
    final out = Platform.environment['CAPTURE_OUT'];
    if (out != null) File(out).writeAsStringSync(jsonEncode({'householdId': hid, 'calls': fake.calls}));
  });

  test('descifra el negocio como lo guarda la web', () async {
    final b = await repo.business();
    expect(b.entitled, isTrue);
    expect(b.enabled, isTrue);
    expect(b.issuer!.name, 'Estudio Emi');
    expect(b.issuer!.defaultTaxPct, '7');
    expect(b.clients.single.name, 'Cliente Uno'); // el perfil no aparece como cliente
    final d = b.documents.single;
    expect([d.title, d.status, d.client.name], ['Documento de cobro 0012', 'SENT', 'Cliente Uno']);
    expect(d.totals.total, '321.00');
  });

  test('escrituras: cifran con el AAD correcto y usan el formato del backend', () async {
    final b = await repo.business();
    await repo.saveIssuer(null, const Issuer(id: '', revision: '0', name: 'Mi Negocio', taxId: '1', defaultTaxPct: '7'));
    var c = fake.calls.last;
    expect([c['method'], c['body']['isIssuer']], ['POST', true]);
    expect(openRow('business_clients', c['body']['id'] as String, c['body']['payload'] as String)['name'], 'Mi Negocio');

    await repo.saveClient(null, const Party(name: 'Otro Cliente', email: 'o@c.com'));
    c = fake.calls.last;
    expect(c['body']['isIssuer'], false);

    await repo.saveClient(b.clients.single, const Party(name: 'Cliente Uno SA'));
    c = fake.calls.last;
    expect([c['method'], c['body']['expectedRevision']], ['PUT', '4']);
    expect(openRow('business_clients', idClient, c['body']['payload'] as String)['name'], 'Cliente Uno SA');

    final payload = docPayload(issuer: const Party(name: 'Mi Negocio'), client: const Party(name: 'Otro Cliente'), items: const [DocItem(description: 'Servicio', quantity: '1', unitPrice: '50', taxPct: '7')], notes: '', terms: '');
    await repo.saveDocument(kind: 'QUOTE', clientId: null, issueDate: '2026-12-22', dueDate: '2027-01-06', currency: 'USD', payload: payload);
    c = fake.calls.last;
    expect([c['method'], c['body']['kind']], ['POST', 'QUOTE']);
    final id = c['body']['id'] as String;
    expect(openRow('business_documents', id, c['body']['payload'] as String)['items'], isNotEmpty);

    final doc = b.documents.single;
    await repo.setDocStatus(doc, 'PAID', payload: doc.payload(paidAtOverride: '2026-12-22'));
    c = fake.calls.last;
    expect([c['path'], c['body']['status'], c['body']['expectedRevision']], ['/api/households/$hid/business/documents/$idDoc/status', 'PAID', '9']);
    expect(openRow('business_documents', idDoc, c['body']['payload'] as String)['paidAt'], '2026-12-22');

    await repo.setDocStatus(doc, 'VOID');
    expect(fake.calls.last['body'].containsKey('payload'), isFalse);
    await repo.removeDraft(doc);
    expect(fake.calls.last['method'], 'DELETE');
    await repo.removeClient(b.clients.single);
    expect(fake.calls.last['query'], {'expectedRevision': '4'});
  });

  test('genera el PDF del documento', () async {
    final d = (await repo.business()).documents.single;
    final bytes = await businessPdf(d, (a) => '\$$a');
    expect(String.fromCharCodes(bytes.sublist(0, 5)), '%PDF-');
    expect(bytes.length, greaterThan(1500));
  });
}
