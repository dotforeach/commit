// Asistente IA: cálculos locales de las herramientas y el protocolo de cada proveedor.
import 'dart:convert';
import 'dart:typed_data';

import 'package:commit_mobile/core/money/converter.dart';
import 'package:commit_mobile/data/ai/ai_chat.dart';
import 'package:commit_mobile/data/ai/ai_settings.dart';
import 'package:commit_mobile/data/ai/drafts.dart';
import 'package:commit_mobile/data/ai/finance_tools.dart';
import 'package:commit_mobile/data/ai/usage.dart';
import 'package:commit_mobile/data/business.dart';
import 'package:commit_mobile/data/models.dart';
import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

Transaction tx(String id, TxType type, String date, String amount, {String account = 'a', String? category = 'food', String description = 'Súper', String? loan}) =>
    Transaction(id: id, accountId: account, categoryId: category, type: type, date: date, amount: amount, description: description, revision: '1', loanDebtId: loan);

final data = FinanceData(
  baseCurrency: 'PAB',
  today: '2026-12-23',
  accounts: const [
    Account(id: 'a', type: AccountType.checking, currency: 'PAB', name: 'Banco', initialBalance: '100', archived: false, includeInNetWorth: true),
    Account(id: 'e', type: AccountType.cash, currency: 'EUR', name: 'Euros', initialBalance: '0', archived: false, includeInNetWorth: true),
  ],
  categories: const [Category(id: 'food', kind: 'EXPENSE', name: 'Comida', archived: false)],
  transactions: [
    tx('1', TxType.income, '2026-12-01', '1000', category: null, description: 'Sueldo'),
    tx('2', TxType.expense, '2026-12-02', '0.10'),
    tx('3', TxType.expense, '2026-12-03', '0.20'),
    tx('4', TxType.expense, '2026-11-15', '50'),
    tx('5', TxType.expense, '2026-12-04', '9', account: 'e'),
    tx('6', TxType.income, '2026-12-05', '500', category: null, loan: 'd'),
  ],
  converter: Converter(const []),
);

Map<String, dynamic> run(String name, [Map<String, dynamic> input = const {}]) => jsonDecode(data.run(name, input)) as Map<String, dynamic>;

class Fake implements HttpClientAdapter {
  Fake(this.replies);
  final List<(int, Map<String, dynamic>)> replies;
  final sent = <RequestOptions>[];
  final bodies = <Map<String, dynamic>>[];
  @override
  Future<ResponseBody> fetch(RequestOptions o, Stream<Uint8List>? s, Future<void>? c) async {
    sent.add(o);
    bodies.add(jsonDecode(jsonEncode(o.data)) as Map<String, dynamic>);
    final (status, body) = replies.removeAt(0);
    return ResponseBody.fromString(jsonEncode(body), status, headers: {Headers.contentTypeHeader: ['application/json']});
  }

  @override
  void close({bool force = false}) {}
}

(Dio, Fake) fake(List<(int, Map<String, dynamic>)> replies) {
  final f = Fake(replies);
  return (Dio()..httpClientAdapter = f, f);
}

void main() {
  group('herramientas', () {
    test('suman exacto, sin préstamos como ingreso ni monedas sin cotización', () {
      final r = run('search_transactions', {'from': '2026-12-01', 'to': '2026-12-31'});
      expect(r['matches'], 5);
      expect(r['totals'], {'currency': 'PAB', 'income': '1000', 'expense': '0.3', 'loan': '500', 'left_out_without_exchange_rate': 1});
    });

    test('agrupan por mes y filtran por categoría', () {
      final r = run('summarize_transactions', {'group_by': 'month', 'category': 'comi'});
      expect([for (final g in r['groups'] as List) (g as Map)['group']], ['2026-11', '2026-12']);
    });

    test('el resumen no expone identificadores', () {
      final r = run('get_overview');
      expect((r['accounts'] as List).first, {'name': 'Banco', 'type': 'CHECKING', 'currency': 'PAB', 'balance': '1549.7'});
      expect(r['accounts_without_exchange_rate'], ['Euros']);
    });

    test('lo que no se pudo cargar se avisa, y los argumentos malos se rechazan', () {
      expect(run('get_debts')['error'], isNotNull);
      expect(() => data.run('search_transactions', {'from': 'ayer'}), throwsA(isA<ToolInputException>()));
      expect(() => data.run('borrar_todo', {}), throwsA(isA<ToolInputException>()));
    });
  });

  group('propuestas', () {
    Map<String, dynamic> lunch([Map<String, dynamic> extra = const {}]) => {'kind': 'expense', 'amount': 8.5, 'account': 'banco', 'category': 'comida', ...extra};

    test('completan fecha, cuenta y categoría', () {
      final d = buildDraft(1, 'propose_movement', lunch(), data);
      expect((d.amount, d.date, d.accountId, d.categoryId, d.currency, d.status), ('8.5', '2026-12-23', 'a', 'food', 'PAB', DraftStatus.pending));
    });

    test('piden lo que falta en vez de adivinar', () {
      for (final bad in [lunch({'account': null}), lunch({'amount': 0}), lunch({'date': '2026-02-30'}), lunch({'category': 'Viajes'})]) {
        expect(() => buildDraft(1, 'propose_movement', bad, data), throwsA(isA<ToolInputException>()), reason: '$bad');
      }
    });

    test('una deuda no necesita cuenta', () {
      final d = buildDraft(1, 'propose_debt', {'name': 'Préstamo de Ana', 'amount': 20, 'debt_kind': 'FAMILY_OR_FRIEND'}, data);
      expect((d.kind, d.currency, d.accountId, d.debtKind), (DraftKind.debt, 'PAB', null, 'FAMILY_OR_FRIEND'));
    });

    test('sin permiso de escritura el modelo no tiene herramientas para proponer', () {
      const s = AiSettings(keys: {AiProvider.claude: 'k'});
      bool proposes(bool canWrite) => AiChat.of(s, dio: Dio(), today: data.today, canWrite: canWrite).tools.any((t) => t.name.startsWith('propose'));
      expect((proposes(false), proposes(true)), (false, true));
    });
  });

  group('transferencias, abonos y Negocio', () {
    FinanceData biz({bool allow = true, bool entitled = true}) => FinanceData(
          baseCurrency: 'PAB',
          today: '2026-12-23',
          accounts: data.accounts,
          categories: data.categories,
          transactions: const [],
          converter: Converter(const []),
          debts: const [Debt(id: 'd1', name: 'Carro', kind: 'CAR_LOAN', currency: 'PAB', status: 'ACTIVE', originalAmount: '1000', payments: [], annualRate: '0.12')],
          allowBusiness: allow,
          business: Business(
            entitled: entitled,
            issuer: const Issuer(id: 'i', revision: '1', name: 'Mi taller', defaultTaxPct: '7', defaultTerms: 'Pago a 30 días'),
            clients: const [Client(id: 'c1', revision: '1', name: 'Ferretería Sol', taxId: '8-888', email: 'sol@example.com')],
            documents: const [
              BizDoc(id: 'x', kind: 'INVOICE', status: 'SENT', number: 3, issueDate: '2026-12-01', dueDate: null, currency: 'PAB', clientId: 'c1', revision: '1', issuer: Party(), client: Party(name: 'Ferretería Sol', taxId: '8-888'), items: [DocItem(description: 'Pintura', quantity: '2', unitPrice: '50')], notes: '', terms: '', paidAt: null),
            ],
          ),
        );

    test('una transferencia pide el destino y lo recibido si cambia la moneda', () {
      final input = <String, dynamic>{'from_account': 'banco', 'to_account': 'euros', 'amount': 20};
      expect(() => buildDraft(1, 'propose_transfer', input, data), throwsA(isA<ToolInputException>()));
      final d = buildDraft(1, 'propose_transfer', {...input, 'amount_received': 18}, data);
      expect((d.accountId, d.toAccountId, d.amount, d.amountIn), ('a', 'e', '20', '18'));
      expect(() => buildDraft(1, 'propose_transfer', {...input, 'to_account': 'banco'}, data), throwsA(isA<ToolInputException>()));
    });

    test('un abono estima el interés como la pantalla de pago', () {
      final d = buildDraft(1, 'propose_debt_payment', {'debt': 'carro', 'amount': 100}, biz());
      expect((d.debtId, d.accountId, d.interest, d.interestEstimated), ('d1', 'a', '10.00', true));
      expect(() => buildDraft(1, 'propose_debt_payment', {'debt': 'carro', 'amount': 5, 'interest': 6}, biz()), throwsA(isA<ToolInputException>()));
    });

    test('Negocio está cerrado hasta que la persona lo permite', () {
      const off = AiSettings(keys: {AiProvider.claude: 'k'});
      List<String> names(AiSettings s, bool canWrite) => [for (final t in AiChat.of(s, dio: Dio(), today: data.today, canWrite: canWrite).tools) t.name];
      expect(names(off, true), isNot(anyOf(contains('get_business'), contains('propose_document'))));
      expect(names(off.copyWith(business: true), true), containsAll(['get_business', 'propose_document']));
      expect(names(off.copyWith(business: true), false), allOf(contains('get_business'), isNot(contains('propose_document'))));
      expect(() => biz(allow: false).run('get_business', {}), throwsA(isA<ToolInputException>()));
      expect(() => buildDraft(1, 'propose_document', {'kind': 'quote'}, biz(allow: false)), throwsA(isA<ToolInputException>()));
      expect(AiSettings.fromJson(off.copyWith(business: true).toJson()).business, isTrue);
    });

    test('la consulta suma lo pendiente sin enviar RUC ni correo del cliente', () {
      final out = biz().run('get_business', {});
      expect((jsonDecode(out) as Map)['pending_collection'], {'PAB': '100'});
      expect(out, isNot(anyOf(contains('8-888'), contains('sol@example.com'))));
    });

    test('un documento usa el impuesto y las condiciones del negocio', () {
      final input = <String, dynamic>{'kind': 'quote', 'client': 'sol', 'items': [{'description': 'Pintura', 'quantity': 2, 'unit_price': 50}]};
      final d = buildDraft(1, 'propose_document', input, biz());
      expect((d.kind, d.amount, d.doc!.clientId, d.doc!.clientName, d.doc!.dueDate, d.doc!.terms), (DraftKind.quote, '107.00', 'c1', 'Ferretería Sol', '2027-01-07', 'Pago a 30 días'));
      expect(() => buildDraft(1, 'propose_document', {...input, 'items': []}, biz()), throwsA(isA<ToolInputException>()));
      expect(() => buildDraft(1, 'propose_document', input, biz(entitled: false)), throwsA(isA<ToolInputException>()));
    });
  });

  group('Claude', () {
    test('ejecuta la herramienta y devuelve el contenido del modelo sin tocarlo', () async {
      final first = [
        {'type': 'thinking', 'thinking': '', 'signature': 'sig'},
        {'type': 'tool_use', 'id': 't1', 'name': 'get_overview', 'input': <String, dynamic>{}},
      ];
      final (dio, f) = fake([
        (200, {'stop_reason': 'tool_use', 'content': first, 'usage': {'input_tokens': 100, 'cache_creation_input_tokens': 900, 'cache_read_input_tokens': 0, 'output_tokens': 40}}),
        (200, {'stop_reason': 'end_turn', 'content': [{'type': 'text', 'text': 'Listo'}], 'usage': {'input_tokens': 200, 'cache_read_input_tokens': 900, 'output_tokens': 15}}),
      ]);
      final chat = ClaudeChat(dio: dio, apiKey: 'sk-ant-x', model: 'claude-opus-5-6', system: 's');
      expect(await chat.ask('hola', data.run), 'Listo');
      // La entrada suma lo nuevo y lo de caché; cada vuelta anota qué se consultó.
      expect([for (final r in chat.rounds) (r.input, r.output, r.cached, r.tools.join())], [(1000, 40, 0, 'get_overview'), (1100, 15, 900, '')]);
      expect(f.sent.first.uri.host, 'api.anthropic.com');
      expect(f.sent.first.headers['x-api-key'], 'sk-ant-x');
      expect(f.sent.first.headers.containsKey('Authorization'), isFalse);
      final messages = f.bodies.last['messages'] as List;
      expect((messages[1] as Map)['content'], first);
      expect((((messages[2] as Map)['content'] as List).single as Map)['tool_use_id'], 't1');
    });

    test('una pregunta que falla no queda en el historial', () async {
      final (dio, _) = fake([(401, {'error': {'message': 'invalid x-api-key'}})]);
      final chat = ClaudeChat(dio: dio, apiKey: 'mala', model: 'claude-haiku-4-5', system: 's');
      await expectLater(chat.ask('hola', data.run), throwsA(isA<AiException>().having((e) => e.message, 'message', contains('API key no es válida'))));
      expect(chat.history, isEmpty);
    });
  });

  group('OpenRouter', () {
    test('exige retención cero y completa la llamada a la herramienta', () async {
      final (dio, f) = fake([
        (200, {'choices': [{'finish_reason': 'tool_calls', 'message': {'role': 'assistant', 'content': null, 'tool_calls': [{'id': 'c1', 'type': 'function', 'function': {'name': 'get_overview', 'arguments': '{}'}}]}}]}),
        (200, {'choices': [{'finish_reason': 'stop', 'message': {'role': 'assistant', 'content': 'Hecho'}}]}),
      ]);
      final chat = OpenRouterChat(dio: dio, apiKey: 'sk-or-x', model: 'x/y', system: 's');
      expect(await chat.ask('hola', data.run), 'Hecho');
      expect(f.sent.first.headers['Authorization'], 'Bearer sk-or-x');
      expect(f.bodies.first['provider'], {'require_parameters': true, 'zdr': true, 'data_collection': 'deny'});
      final last = (f.bodies.last['messages'] as List).last as Map;
      expect(last['role'], 'tool');
      expect(last['tool_call_id'], 'c1');
    });
  });

  test('OpenRouter cuenta los tokens y el historial se guarda por cuenta, con tope', () async {
    final r = AiRound.openRouter({'prompt_tokens': 500, 'completion_tokens': 20, 'prompt_tokens_details': {'cached_tokens': 300}}, ['get_debts']);
    expect((r.input, r.output, r.cached), (500, 20, 300));
    FlutterSecureStorage.setMockInitialValues({});
    final store = AiUsageStore();
    for (var i = 0; i <= maxUsageEntries; i++) {
      await store.add('u1', AiUsageEntry(at: '$i', question: 'p$i', model: 'm', rounds: [r, r]));
    }
    final all = await store.read('u1');
    expect((all.length, all.first.question, all.first.input, all.first.output), (maxUsageEntries, 'p$maxUsageEntries', 1000, 40));
    expect(await store.read('u2'), isEmpty);
    await store.forget('u1');
    expect(await store.read('u1'), isEmpty);
  });

  test('las claves se guardan por cuenta y se pueden borrar; sin aceptar el aviso no está listo', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final store = AiStore();
    const s = AiSettings(keys: {AiProvider.claude: 'sk-ant-x'});
    expect(s.ready, isFalse);
    await store.write('u1', s.copyWith(consentVersion: aiConsentVersion));
    expect((await store.read('u1')).ready, isTrue);
    expect((await store.read('u2')).keys, isEmpty);
    await store.forget('u1');
    expect((await store.read('u1')).accepted, isFalse);
  });
}
