// Las escrituras de la app cifran con el AAD correcto y arman los cuerpos que pide el backend.
// Si se define CAPTURE_OUT, vuelca los pedidos a ese archivo para validarlos con los esquemas zod
// reales del backend (ver `tool/validate_bodies.mjs`).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:commit_mobile/core/api/api_client.dart';
import 'package:commit_mobile/core/api/me.dart';
import 'package:commit_mobile/core/crypto/aead.dart';
import 'package:commit_mobile/core/crypto/b64.dart';
import 'package:commit_mobile/core/crypto/key_vault.dart';
import 'package:commit_mobile/data/household_repository.dart';
import 'package:commit_mobile/data/attachments.dart';
import 'package:commit_mobile/data/investments.dart';
import 'package:commit_mobile/data/models.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

final fx = jsonDecode(File('test/fixtures/crypto_fixture.json').readAsStringSync()) as Map<String, dynamic>;
final hid = fx['householdId'] as String;

class Recorder implements HttpClientAdapter {
  final calls = <Map<String, dynamic>>[];
  Uint8List? lastFile;
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? body, Future<void>? cancel) async {
    Object? data = o.data;
    if (data is FormData) {
      data = {for (final f in data.fields) f.key: f.value};
      final raw = Uint8List.fromList(await body!.expand((c) => c).toList());
      // Cuerpo multipart: el archivo es lo que sigue al encabezado de la parte `file`, hasta el borde.
      final text = String.fromCharCodes(raw);
      final at = text.indexOf('name="file"');
      final start = text.indexOf('\r\n\r\n', at) + 4;
      final end = text.lastIndexOf('\r\n--', text.length);
      lastFile = Uint8List.sublistView(raw, start, end);
    }
    calls.add({'method': o.method, 'path': o.path, 'query': o.queryParameters, 'body': data});
    // Las altas de movimientos devuelven lo enviado, con revisión (como el servidor).
    final echo = o.data is FormData ? {} : o.path.endsWith('/transactions') && o.data is Map ? {'items': [for (final i in (o.data as Map)['items'] as List) {...(i as Map), 'revision': '1', 'deletedAt': null}]} : {'items': []};
    return ResponseBody.fromString(jsonEncode(echo), 200, headers: {Headers.contentTypeHeader: ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

Map<String, dynamic> open(String table, String id, String payload) =>
    decryptPayload(fromBase64(payload), fromBase64(fx['householdKey'] as String), payloadAad(table, id, hid, 1)) as Map<String, dynamic>;

void main() {
  late Recorder rec;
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
    rec = Recorder();
    final api = ApiClient(jar: CookieJar(), dio: Dio(BaseOptions(baseUrl: 'http://fake'))..httpClientAdapter = rec);
    repo = HouseholdRepository(api: api, vault: vault, household: me.households.first);
  });

  tearDownAll(() {
    final out = Platform.environment['CAPTURE_OUT'];
    if (out != null) File(out).writeAsStringSync(jsonEncode({'householdId': hid, 'calls': rec.calls}));
  });

  const acc = '0198a1b2-0000-7000-8000-0000000000b1';
  const cat = '0198a1b2-0000-7000-8000-0000000000a2';

  test('movimiento nuevo, edición y transferencia', () async {
    await repo.createTransaction(type: TxType.expense, accountId: acc, categoryId: cat, date: '2026-12-21', amount: '12.5', description: 'Café ☕');
    var c = rec.calls.last;
    var item = (c['body']['items'] as List).single as Map<String, dynamic>;
    expect(open('transactions', item['id'] as String, item['payload'] as String), {'amount': '12.5', 'description': 'Café ☕', 'notes': null});

    final t = Transaction(id: item['id'] as String, accountId: acc, categoryId: cat, type: TxType.expense, date: '2026-12-21', amount: '12.5', description: 'Café ☕', revision: '7');
    await repo.updateTransaction(t, type: TxType.income, accountId: acc, categoryId: null, date: '2026-12-22', amount: '20', description: 'Reembolso');
    c = rec.calls.last;
    expect(c['method'], 'PUT');
    item = (c['body']['items'] as List).single as Map<String, dynamic>;
    expect(item['expectedRevision'], '7');
    expect(open('transactions', t.id, item['payload'] as String)['description'], 'Reembolso');

    await repo.createTransfer(fromAccountId: acc, toAccountId: '0198a1b2-0000-7000-8000-0000000000b2', date: '2026-12-21', amountOut: '10', amountIn: '10', description: 'Mover');
    final legs = (rec.calls.last['body']['items'] as List).cast<Map<String, dynamic>>();
    expect(legs.map((l) => l['type']), ['TRANSFER_OUT', 'TRANSFER_IN']);
    expect(legs[0]['transferGroupId'], legs[1]['transferGroupId']);
    await repo.deleteTransaction(t);
    expect(rec.calls.last['query'], {'expectedRevision': '7'});
  });

  test('cuenta de tarjeta: cuenta y datos de tarjeta cifrados con su propia tabla', () async {
    await repo.createAccount(const AccountDraft(name: 'Visa', type: AccountType.creditCard, currency: 'USD', initialBalance: '300', card: CardInfo(closingDay: 25, dueDay: 10, lastFour: '4242', creditLimit: '2000')));
    final b = rec.calls.last['body'] as Map<String, dynamic>;
    expect(open('accounts', b['id'] as String, b['payload'] as String)['name'], 'Visa');
    final card = b['creditCard'] as Map<String, dynamic>;
    expect(open('credit_cards', b['id'] as String, card['payload'] as String)['lastFour'], '4242');
    expect(card['closingDay'], 25);
  });

  test('presupuesto: cada ítem se cifra con su propio ID y se conserva al editar', () async {
    await repo.createBudget(2026, 12, const BudgetDraft(method: 'CATEGORY', currency: 'USD', expectedIncome: '1850', items: [BudgetDraftItem(categoryId: cat, amount: '100')]));
    final b = rec.calls.last['body'] as Map<String, dynamic>;
    final item = (b['items'] as List).single as Map<String, dynamic>;
    expect(open('budget_items', item['id'] as String, item['payload'] as String), {'amount': '100'});
    expect(open('budgets', b['id'] as String, b['payload'] as String), {'expectedIncome': '1850'});

    final existing = Budget(id: b['id'] as String, year: 2026, month: 12, method: 'CATEGORY', currency: 'USD', expectedIncome: '1850', revision: '3', items: [BudgetItem(id: item['id'] as String, categoryId: cat, amount: '100', alertThreshold: 80, rollover: false)]);
    await repo.updateBudget(existing, const BudgetDraft(method: 'CATEGORY', currency: 'USD', expectedIncome: null, items: [BudgetDraftItem(categoryId: cat, amount: '150')]));
    final updated = (rec.calls.last['body']['items'] as List).single as Map<String, dynamic>;
    expect(updated['id'], item['id']);
  });

  test('deuda, pago (gasto + pago juntos) y meta con aporte', () async {
    await repo.createDebt(const DebtDraft(name: 'Auto', kind: 'CAR_LOAN', currency: 'USD', originalAmount: '10000', startDate: '2026-01-01', annualRate: '0.125', minimumPayment: '300', termMonths: 48, paymentDay: 5));
    final d = rec.calls.last['body'] as Map<String, dynamic>;
    expect(open('debts', d['id'] as String, d['payload'] as String)['annualRate'], '0.125');

    final debt = Debt(id: d['id'] as String, name: 'Auto', kind: 'CAR_LOAN', currency: 'USD', status: 'ACTIVE', originalAmount: '10000', payments: const [], revision: '1');
    await repo.addDebtPayment(debt, date: '2026-12-05', accountId: acc, categoryId: cat, amount: '300', principalPart: '200', interestPart: '100', description: 'Pago de Auto');
    final p = rec.calls.last['body'] as Map<String, dynamic>;
    expect(open('debt_payments', p['id'] as String, p['payload'] as String)['principalPart'], '200');
    final tx = p['transaction'] as Map<String, dynamic>;
    expect(open('transactions', tx['id'] as String, tx['payload'] as String)['amount'], '300');

    await repo.createGoal(const GoalDraft(name: 'Viaje', kind: 'SAVINGS_GOAL', currency: 'USD', targetAmount: '1000', targetDate: '2027-06-01'));
    final g = rec.calls.last['body'] as Map<String, dynamic>;
    expect(open('savings_goals', g['id'] as String, g['payload'] as String)['targetAmount'], '1000');
    final goal = Goal(id: g['id'] as String, name: 'Viaje', kind: 'SAVINGS_GOAL', currency: 'USD', status: 'ACTIVE', targetAmount: '1000', contributions: const []);
    await repo.contribute(goal, amount: '-50', date: '2026-12-21', note: 'retiro');
    final c = rec.calls.last['body'] as Map<String, dynamic>;
    expect(open('goal_contributions', c['id'] as String, c['payload'] as String), {'amount': '-50', 'note': 'retiro'});
  });

  test('deuda con dinero recibido: entra a la cuenta como ajuste marcado, no como ingreso', () async {
    final before = rec.calls.length;
    await repo.createDebt(const DebtDraft(name: 'Tío', kind: 'FAMILY_OR_FRIEND', currency: 'USD', originalAmount: '500', startDate: '2026-12-22'), receivedIn: acc);
    final calls = rec.calls.sublist(before);
    final debtId = (calls.first['body'] as Map<String, dynamic>)['id'] as String;
    final t = (calls.last['body']['items'] as List).single as Map<String, dynamic>;
    expect((t['type'], t['accountId'], t['date']), ('ADJUSTMENT_IN', acc, '2026-12-22'));
    expect(open('transactions', t['id'] as String, t['payload'] as String), {'amount': '500', 'description': 'Préstamo: Tío', 'notes': null, 'loanDebtId': debtId});
  });

  test('cotización manual: el monto viaja cifrado y el tipo de dólar se guarda en ajustes', () async {
    await repo.addManualRate(base: 'USD', quote: 'ARS', rateType: 'blue', date: '2026-12-22', rate: '1250.5');
    final b = rec.calls.last['body'] as Map<String, dynamic>;
    expect(open('household_exchange_rates', b['id'] as String, b['payload'] as String), {'rate': '1250.5'});
    await repo.setUsdRateType('blue');
    expect(rec.calls.last['body'], {'usdRateType': 'blue'});
  });

  test('regla recurrente: alta, cambio de calendario y ocurrencia confirmada', () async {
    const draft = RuleDraft(accountId: acc, categoryId: null, type: 'EXPENSE', frequency: 'MONTHLY', interval: 1, dayOfMonth: 5, startDate: '2026-03-10', endDate: null, autoPost: false, isSalary: false, active: true, amount: '650', description: 'Alquiler');
    await repo.createRule(draft);
    final b = rec.calls.last['body'] as Map<String, dynamic>;
    expect(b['nextRunOn'], '2026-04-05');
    expect(open('recurring_rules', b['id'] as String, b['payload'] as String), {'amount': '650', 'description': 'Alquiler'});

    final rule = RecurringRule(id: b['id'] as String, accountId: acc, categoryId: null, type: 'EXPENSE', frequency: 'MONTHLY', interval: 1, dayOfMonth: 5, startDate: '2026-03-10', endDate: null, nextRunOn: '2026-04-05', autoPost: false, isSalary: false, active: true, amount: '650', description: 'Alquiler', revision: '2');
    await repo.updateRule(rule, draft, '2026-12-21');
    expect(rec.calls.last['body']['nextRunOn'], rule.nextRunOn); // mismo calendario: no cambia
    await repo.postOccurrences(rule, ['2026-04-05'], '700', '2026-05-05', true);
    final o = rec.calls.last['body'] as Map<String, dynamic>;
    final tx = (o['transactions'] as List).single as Map<String, dynamic>;
    expect(open('transactions', tx['id'] as String, tx['payload'] as String)['amount'], '700');
    await repo.postOccurrences(rule, ['2026-04-05'], null, '2026-05-05', true); // omitir
    expect(rec.calls.last['body']['transactions'], isEmpty);
  });

  test('compra en cuotas: plan, gasto total y una cuota por resumen', () async {
    const card = Account(id: acc, type: AccountType.creditCard, name: 'Visa', currency: 'USD', initialBalance: '0', archived: false, includeInNetWorth: true, revision: '1', card: CardInfo(closingDay: 25, dueDay: 10));
    await repo.createInstallmentPlan(card, date: '2026-11-28', total: '100', count: 3, categoryId: cat, description: 'Laptop');
    final b = rec.calls.last['body'] as Map<String, dynamic>;
    expect(open('installment_plans', b['id'] as String, b['payload'] as String), {'totalAmount': '100', 'installmentAmount': '33.33'});
    final ins = (b['installments'] as List).cast<Map<String, dynamic>>();
    expect(ins.map((i) => (i['dueMonth'] as String)), ['2026-12-01', '2027-01-01', '2027-02-01']);
    expect(open('card_installments', ins.last['id'] as String, ins.last['payload'] as String)['amount'], '33.34');
    expect(b['firstStatementOn'], '2026-12-25');
  });

  test('plazo fijo, cobro, activo, precio y operación', () async {
    await repo.createDeposit(const DepositDraft(accountId: acc, currency: 'USD', rateType: 'FIXED', startDate: '2026-12-21', maturityDate: '2027-01-20', autoRenew: false, institution: 'Banco', principal: '1000', annualRate: '0.05'), 'Plazo fijo Banco');
    final d = rec.calls.last['body'] as Map<String, dynamic>;
    expect(open('fixed_term_deposits', d['id'] as String, d['payload'] as String), {'institution': 'Banco', 'principal': '1000', 'annualRate': '0.05'});

    final dep = Deposit(id: d['id'] as String, accountId: acc, currency: 'USD', rateType: 'FIXED', startDate: '2026-12-21', maturityDate: '2027-01-20', autoRenew: false, status: 'ACTIVE', revision: '4', institution: 'Banco', principal: '1000', annualRate: '0.05');
    await repo.collectDeposit(dep, date: '2027-01-20', interest: '4.11', incomeCategoryId: cat, description: 'Cobro');
    final c = rec.calls.last['body'] as Map<String, dynamic>;
    expect(c['expectedRevision'], '4');
    expect(c['interest'], isNotNull);
    await repo.collectDeposit(dep, date: '2027-01-20', interest: '0', incomeCategoryId: null, description: 'Cobro');
    expect(rec.calls.last['body']['interest'], isNull);

    final assetId = await repo.createAsset(assetClass: 'STOCK', currency: 'USD', symbol: 'AAPL', name: 'Apple');
    expect(open('assets', assetId, rec.calls.last['body']['payload'] as String), {'symbol': 'AAPL', 'name': 'Apple', 'market': null});
    await repo.addPrice(assetId, '2026-12-21', '190.5');
    await repo.addTrade(accountId: acc, assetId: assetId, type: 'BUY', date: '2026-12-21', quantity: '2', unitPrice: '100', fees: '1', description: 'Compra AAPL');
    final t = rec.calls.last['body'] as Map<String, dynamic>;
    expect(open('investment_transactions', t['id'] as String, t['payload'] as String)['quantity'], '2');
    final cash = t['cash'] as Map<String, dynamic>;
    expect(open('transactions', cash['id'] as String, cash['payload'] as String)['amount'], '201.0');
  });

  test('comprobante: el archivo y su nombre viajan cifrados y se abren con la clave del hogar', () async {
    final photo = Uint8List.fromList([0xff, 0xd8, 0xff, 0xe0, 1, 2, 3, 4, 5]);
    expect(detectType(photo), 'image/jpeg');
    expect(detectType(Uint8List.fromList([0x3c, 0x68, 0x74, 0x6d, 0x6c])), isNull); // HTML no se acepta
    expect(safeType('text/html'), 'application/octet-stream');
    await repo.addAttachment(transactionId: '0198a1b2-0000-7000-8000-0000000000c1', name: 'recibo.jpg', mime: 'image/jpeg', bytes: photo);
    final b = rec.calls.last['body'] as Map<String, dynamic>;
    expect(b['transactionId'], '0198a1b2-0000-7000-8000-0000000000c1');
    expect(b.containsKey('debtId'), false);
    expect(open('attachments', b['id'] as String, b['payload'] as String), {'name': 'recibo.jpg', 'mime': 'image/jpeg', 'size': 9});
    final plain = aeadDecrypt(rec.lastFile!, fromBase64(fx['householdKey'] as String), payloadAad('attachment_files', b['id'] as String, hid, 1));
    expect(plain, photo);
    // el archivo con el AAD de otra tabla no se abre
    expect(() => aeadDecrypt(rec.lastFile!, fromBase64(fx['householdKey'] as String), payloadAad('attachments', b['id'] as String, hid, 1)), throwsA(isA<CryptoException>()));
  });
}
