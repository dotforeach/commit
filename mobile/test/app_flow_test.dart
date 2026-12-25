// Flujo completo de la app contra un servidor simulado: iniciar sesión → desbloquear con la clave de
// descifrado (Argon2id + X-Wing reales) → ver el plan, los movimientos y las cuentas descifrados.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:commit_mobile/app.dart';
import 'package:commit_mobile/features/home/home_screen.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:commit_mobile/core/api/api_client.dart';
import 'package:commit_mobile/core/crypto/aead.dart';
import 'package:commit_mobile/core/crypto/b64.dart';
import 'package:commit_mobile/state/ai.dart';
import 'package:commit_mobile/state/data.dart';
import 'package:commit_mobile/state/session.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:commit_mobile/state/settings.dart';
import 'package:cookie_jar/cookie_jar.dart';
import 'package:dio/dio.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

final fx = jsonDecode(File('test/fixtures/crypto_fixture.json').readAsStringSync()) as Map<String, dynamic>;
final hid = fx['householdId'] as String;
final hkey = fromBase64(fx['householdKey'] as String);

String seal(String table, String id, Object data) => toBase64(encryptPayload(data, hkey, payloadAad(table, id, hid, 1)));

String _today([int dayOffset = 0]) {
  final d = DateTime.now().add(Duration(days: dayOffset));
  return '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

const idSalary = '0198a1b2-0000-7000-8000-0000000000a1';
const idInsurance = '0198a1b2-0000-7000-8000-0000000000a2';
const idAcc = '0198a1b2-0000-7000-8000-0000000000b1';
const idTxIncome = '0198a1b2-0000-7000-8000-0000000000c1';
const idTxExpense = '0198a1b2-0000-7000-8000-0000000000c2';
const idSavings = '0198a1b2-0000-7000-8000-0000000000b2';
const idDebt = '0198a1b2-0000-7000-8000-0000000000d1';
const idIssuer = '0198a1b2-0000-7000-8000-0000000000e1';

Map<String, dynamic> _account(String id, String name) => {
      'id': id, 'type': 'CHECKING', 'currency': 'PAB', 'archivedAt': null, 'deletedAt': null, 'keyVersion': 1, 'creditCard': null,
      'payload': seal('accounts', id, {'name': name, 'initialBalance': '100', 'institution': null, 'color': null, 'icon': null, 'includeInNetWorth': true}),
    };

Map<String, dynamic> route(String method, String path) {
  final base = '/api/households/$hid';
  final key = '$method $path';
  switch (key) {
    case 'POST /api/auth/login':
      return {'accessToken': 'tok', 'expiresIn': 900};
    case 'GET /api/me':
      final wrap = fx['wrap'] as Map<String, dynamic>;
      return {
        'user': {'id': fx['userId'], 'email': 'ana@example.com', 'displayName': 'Ana', 'username': null, 'defaultHouseholdId': hid},
        'keys': (fx['me'] as Map)['keys'],
        'households': [
          {
            'id': hid,
            'baseCurrency': 'PAB',
            'isPersonal': true,
            'currentKeyVersion': 1,
            'payload': '',
            'keyVersion': 1,
            'role': 'OWNER',
            'status': 'ACTIVE',
            'memberKeys': [
              {'version': 1, 'wrappedKey': null, 'signature': null, 'wrappedKeyPq': wrap['wrappedKeyPq'], 'signaturePq': wrap['signaturePq'], 'wrappedById': fx['userId'], 'wrappedBySigningPublicKey': null},
            ],
          }
        ],
      };
    case 'GET /api/me/notifications':
      return {'items': []};
    case 'GET /api/currencies':
      return {'_list': [{'code': 'PAB', 'symbol': 'B/.', 'decimals': 2}, {'code': 'USD', 'symbol': r'$', 'decimals': 2}]};
    case _ when key == 'GET $base/accounts':
      return {
        'items': [
          {'id': idAcc, 'type': 'CHECKING', 'currency': 'PAB', 'archivedAt': null, 'deletedAt': null, 'keyVersion': 1, 'creditCard': null,
            'payload': seal('accounts', idAcc, {'name': 'Cuenta Ñ', 'initialBalance': '100', 'institution': null, 'color': null, 'icon': null, 'includeInNetWorth': true})}
        ]
      };
    case _ when key == 'GET $base/categories':
      return {
        'items': [
          {'id': idSalary, 'kind': 'INCOME', 'parentId': null, 'budgetGroup': null, 'archivedAt': null, 'keyVersion': 1, 'payload': seal('categories', idSalary, {'name': 'BlueCore', 'icon': 'work', 'color': '#e8917f'})},
          {'id': idInsurance, 'kind': 'EXPENSE', 'parentId': null, 'budgetGroup': 'NEEDS', 'archivedAt': null, 'keyVersion': 1, 'payload': seal('categories', idInsurance, {'name': 'Seguro del auto', 'icon': 'directions_car', 'color': '#d7e88f'})},
        ]
      };
    case _ when key == 'GET $base/transactions':
      return {
        'items': [
          {'id': idTxIncome, 'accountId': idAcc, 'categoryId': idSalary, 'type': 'INCOME', 'status': 'CLEARED', 'date': _today(), 'transferGroupId': null, 'deletedAt': null, 'keyVersion': 1, 'revision': '1',
            'payload': seal('transactions', idTxIncome, {'amount': '1850', 'description': 'Sueldo', 'notes': null})},
          {'id': idTxExpense, 'accountId': idAcc, 'categoryId': idInsurance, 'type': 'EXPENSE', 'status': 'CLEARED', 'date': _today(), 'transferGroupId': null, 'deletedAt': null, 'keyVersion': 1, 'revision': '2',
            'payload': seal('transactions', idTxExpense, {'amount': '20.83', 'description': 'Seguro', 'notes': null})},
        ],
        'hasMore': false,
        'nextSince': '2',
      };
    case _ when key == 'GET $base/business':
      return {
        'entitled': true,
        'clients': [
          {'id': idIssuer, 'isIssuer': true, 'revision': '1', 'keyVersion': 1, 'payload': seal('business_clients', idIssuer, {'name': 'Mi taller', 'defaultTaxPct': '7'})},
        ],
        'documents': [],
      };
    case _ when key == 'GET $base/budgets' || key == 'GET $base/debts' || key == 'GET $base/goals':
      return {'items': []};
  }
  throw StateError('Ruta no simulada: $method $path');
}

/// Proveedor de IA simulado: primero pide el resumen y luego responde.
class FakeAi implements HttpClientAdapter {
  final bodies = <String>[];

  /// Si no está vacío, la siguiente respuesta es llamar a esta herramienta (y luego contestar).
  ({String name, Map<String, dynamic> input})? call;

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    bodies.add(jsonEncode(options.data));
    final next = call;
    call = null;
    final reply = next != null
        ? {'stop_reason': 'tool_use', 'content': [{'type': 'tool_use', 'id': 't${bodies.length}', 'name': next.name, 'input': next.input}]}
        : bodies.length == 1
        ? {'stop_reason': 'tool_use', 'content': [{'type': 'tool_use', 'id': 't1', 'name': 'get_overview', 'input': <String, dynamic>{}}]}
        : bodies.length == 3
            ? {'stop_reason': 'tool_use', 'content': [{'type': 'tool_use', 'id': 't2', 'name': 'propose_movement', 'input': {'kind': 'expense', 'amount': 8.5, 'description': 'Almuerzo'}}]}
            : {'stop_reason': 'end_turn', 'content': [{'type': 'text', 'text': bodies.length == 2 ? 'Gastaste B/. 20.83' : 'Revisa y guarda'}]};
    return ResponseBody.fromString(jsonEncode({...reply, 'usage': {'input_tokens': 1200, 'output_tokens': 30}}), 200, headers: FakeAdapter._json);
  }

  @override
  void close({bool force = false}) {}
}

class FakeAdapter implements HttpClientAdapter {
  final requests = <String>[];
  final saved = <Map<String, dynamic>>[];

  /// Cuerpos de lo que se guardó fuera de movimientos sueltos (transferencias, abonos, documentos).
  final posts = <String, Map<String, dynamic>>{};

  /// Agrega una segunda cuenta, una deuda y el perfil de Negocio.
  bool extras = false;

  /// Historial del asistente tal como lo guardaría el servidor (bytes cifrados).
  final conversations = <String, Map<String, dynamic>>{};
  final messages = <String, List<Map<String, dynamic>>>{};

  ResponseBody? _history(RequestOptions o) {
    final path = o.path.split('/ai/conversations');
    if (path.length != 2) return null;
    final parts = path[1].split('/').where((p) => p.isNotEmpty).toList();
    final body = o.data is Map ? (o.data as Map).cast<String, dynamic>() : <String, dynamic>{};
    final Object reply;
    if (parts.isEmpty && o.method == 'POST') {
      conversations[body['id'] as String] = {...body, 'createdAt': '2026-12-24T10:00:00Z', 'updatedAt': '2026-12-24T10:00:00Z'};
      messages[body['id'] as String] = [];
      reply = {};
    } else if (parts.isEmpty) {
      reply = {'items': conversations.values.toList()};
    } else if (o.method == 'GET') {
      reply = {...conversations[parts.first]!, 'messages': messages[parts.first]};
    } else if (o.method == 'POST') {
      messages[parts.first]!.addAll([for (final m in body['items'] as List) <String, dynamic>{...m as Map}]);
      reply = {};
    } else if (o.method == 'PUT') {
      messages[parts.first]!.firstWhere((m) => m['id'] == parts.last).addAll(body);
      reply = {};
    } else {
      conversations.remove(parts.first);
      reply = {};
    }
    return ResponseBody.fromString(jsonEncode(reply), 200, headers: _json);
  }

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final key = '${options.method} ${options.path}';
    requests.add(key);
    final history = _history(options);
    if (history != null) return history;
    if (options.path == '/api/auth/refresh') return ResponseBody.fromString(jsonEncode({'message': 'Sesión vencida'}), 401, headers: _json);
    if (options.method == 'POST' && (options.path.endsWith('/payments') || options.path.endsWith('/business/documents') || (options.path.endsWith('/transactions') && ((options.data as Map)['items'] as List).length == 2))) {
      posts[options.path.split('/').last] = (options.data as Map).cast<String, dynamic>();
      return ResponseBody.fromString('{}', 200, headers: _json);
    }
    if (options.method == 'POST' && options.path.endsWith('/transactions')) {
      final item = ((options.data as Map)['items'] as List).single as Map<String, dynamic>;
      saved.add(item);
      return ResponseBody.fromString(jsonEncode({'items': [{...item, 'deletedAt': null, 'revision': '3'}]}), 200, headers: _json);
    }
    final r = route(options.method, options.path);
    if (extras && options.path.endsWith('/accounts')) (r['items'] as List).add(_account(idSavings, 'Ahorro'));
    if (extras && options.path.endsWith('/debts')) {
      (r['items'] as List).add({'id': idDebt, 'kind': 'PERSONAL_LOAN', 'currency': 'PAB', 'status': 'ACTIVE', 'revision': '1', 'keyVersion': 1, 'rateType': 'NONE', 'amortization': 'FRENCH', 'startDate': _today(), 'accountId': null, 'payments': [], 'payload': seal('debts', idDebt, {'name': 'Préstamo de Ana', 'originalAmount': '500'})});
    }
    return ResponseBody.fromString(jsonEncode(r.containsKey('_list') ? r['_list'] : r), 200, headers: _json);
  }

  static const _json = {Headers.contentTypeHeader: ['application/json']};
  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PackageInfo.setMockInitialValues(appName: 'Commit', packageName: 'com.example.commit', version: '1.9.0', buildNumber: '11', buildSignature: '');
  GoogleFonts.config.allowRuntimeFetching = false;

  testWidgets('login → desbloqueo → plan con datos descifrados', (tester) async {
    await initializeDateFormatting('es');
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);

    final adapter = FakeAdapter();
    final api = ApiClient(jar: CookieJar(), dio: Dio(BaseOptions(baseUrl: 'http://fake'))..httpClientAdapter = adapter);
    FlutterSecureStorage.setMockInitialValues({});
    final ai = FakeAi();
    final container = ProviderContainer(overrides: [sharedPrefsProvider.overrideWithValue(prefs), apiClientProvider.overrideWithValue(api), aiHttpProvider.overrideWithValue(Dio()..httpClientAdapter = ai)]);
    addTearDown(container.dispose);

    await tester.pumpWidget(UncontrolledProviderScope(container: container, child: const CommitApp()));
    await tester.pumpAndSettle();
    expect(find.text('Ingresar'), findsWidgets); // sin sesión: pantalla de login

    await tester.enterText(find.byType(TextField).at(0), 'ana@example.com');
    await tester.enterText(find.byType(TextField).at(1), 'contraseña-de-login');
    await tester.tap(find.widgetWithText(FilledButton, 'Ingresar'));
    await tester.pumpAndSettle();
    expect(find.text('Hola, Ana'), findsOneWidget); // sesión abierta, bóveda bloqueada

    // clave incorrecta → error, sigue bloqueada
    await tester.enterText(find.byType(TextField), 'clave equivocada');
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(FilledButton, 'Desbloquear'));
      await Future<void>.delayed(const Duration(seconds: 4));
    });
    await tester.pumpAndSettle();
    expect(find.text('Clave de descifrado incorrecta'), findsOneWidget);

    // clave correcta → inicio con el resumen del mes descifrado
    await tester.enterText(find.byType(TextField), fx['passphrase'] as String);
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(FilledButton, 'Desbloquear'));
      await Future<void>.delayed(const Duration(seconds: 4));
    });
    await tester.pumpAndSettle();
    expect(find.text('Commit'), findsWidgets);
    expect(find.text('B/. 1,850.00'), findsWidgets);
    expect(find.text('B/. 20.83'), findsWidgets);
    expect(find.text('B/. 1,829.17'), findsWidgets);
    // Tablet en vertical: columna centrada
    tester.view.physicalSize = const Size(1000, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(HomeScreen)).width, 720);
    // Tablet en horizontal: casi todo el ancho, sin desbordes
    tester.view.physicalSize = const Size(1600, 1000);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byType(HomeScreen)).width, closeTo(1536, .01));
    // Tamaño de texto ajustable: sin desbordes en los extremos, y el texto crece o se achica
    final before = tester.getSize(find.text('Commit').first).height;
    await container.read(settingsProvider.notifier).setFontScale(1.3);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.text('Commit').first).height, greaterThan(before));
    await container.read(settingsProvider.notifier).setFontScale(0.8);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.text('Commit').first).height, lessThan(before));
    await container.read(settingsProvider.notifier).setFontScale(2.5); // fuera de rango: se limita
    expect(container.read(settingsProvider).fontScale, maxFontScale);
    await container.read(settingsProvider.notifier).setFontScale(1.0);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Sueldo'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Sueldo'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Commit v1.9.0 (11)'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Commit v1.9.0 (11)'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Plan'), -300, scrollable: find.byType(Scrollable).first);

    // Plan de finanzas: categorías descifradas
    await tester.tap(find.text('Plan'));
    await tester.pumpAndSettle();
    expect(find.text('Plan de finanzas'), findsOneWidget);
    expect(find.text('BlueCore'), findsOneWidget);
    expect(find.text('Seguro del auto'), findsOneWidget);

    // Menú "Vistas del plan": en un teléfono con barra de estado no la invade y se desplaza hasta el final
    tester.view.physicalSize = const Size(1080, 2000);
    tester.view.devicePixelRatio = 2.75;
    tester.view.padding = const FakeViewPadding(top: 110);
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.dashboard_outlined));
    await tester.pumpAndSettle();
    expect(find.text('Vistas del plan'), findsOneWidget);
    expect(tester.getTopLeft(find.text('Vistas del plan')).dy, greaterThan(110 / 2.75));
    await tester.ensureVisible(find.text('Mi progreso'));
    await tester.pumpAndSettle();
    expect(find.text('Mi progreso').hitTestable(), findsOneWidget);
    await tester.ensureVisible(find.text('Cuentas'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cuentas'));
    await tester.pumpAndSettle();
    expect(find.text('Cuenta Ñ'), findsOneWidget);
    // saldo = 100 + 1850 − 20.83
    expect(find.text('B/. 1,929.17'), findsWidgets);

    // Asistente IA: sin configurar no deja preguntar; hay que aceptar el aviso antes de poner la clave
    container.read(routerProvider).push('/asistente');
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Configurar'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('ai-key')), findsNothing);
    final list = find.byType(Scrollable).last;
    await tester.scrollUntilVisible(find.byType(CheckboxListTile), 300, scrollable: list);
    await tester.tap(find.byType(CheckboxListTile));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Aceptar y continuar'), 200, scrollable: list);
    await tester.tap(find.text('Aceptar y continuar'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.byKey(const Key('ai-key')), 200, scrollable: list);
    await tester.enterText(find.byKey(const Key('ai-key')), 'sk-ant-prueba');
    await tester.scrollUntilVisible(find.text('Guardar y usar'), 200, scrollable: list);
    await tester.tap(find.text('Guardar y usar'));
    await tester.pumpAndSettle();
    expect(container.read(aiSettingsProvider).value!.ready, isTrue);
    container.read(routerProvider).pop();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 5)); // se va el aviso de «Listo»
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '¿Cuánto gasté?');
    await tester.tap(find.byTooltip('Enviar'));
    await tester.pumpAndSettle();
    expect(find.text('Gastaste B/. 20.83'), findsOneWidget);
    expect(ai.bodies.last, contains('Cuenta Ñ')); // el resultado de la herramienta lleva datos descifrados
    expect(ai.bodies.last, isNot(contains('ana@example.com')));
    expect(tester.takeException(), isNull);
    // Dos vueltas (consulta y respuesta): se suman y quedan en el historial
    expect(find.text('Entrada 2,400 · Salida 60 tokens'), findsOneWidget);
    expect(find.text('Esta conversación: 1 mensaje · entrada 2,400 · salida 60 tokens'), findsOneWidget);
    await tester.tap(find.byTooltip('Consumo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('¿Cuánto gasté?'));
    await tester.pumpAndSettle();
    expect(find.text('Paso 1: entrada 1,200, salida 30 · consultó resumen de cuentas'), findsOneWidget);
    expect(find.text('Paso 2: entrada 1,200, salida 30 · respuesta'), findsOneWidget);
    expect(tester.takeException(), isNull);
    container.read(routerProvider).pop();
    await tester.pumpAndSettle();

    // Registrar por chat: se propone, y solo se guarda al tocar Guardar
    await tester.enterText(find.byType(TextField), 'pagué el almuerzo, 8.50');
    await tester.tap(find.byTooltip('Enviar'));
    await tester.pumpAndSettle();
    expect(find.text('Gasto · B/. 8.50'), findsOneWidget);
    expect(adapter.saved, isEmpty);
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Guardar'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('✓ Guardado'), findsOneWidget);
    expect(adapter.saved.single['type'], 'EXPENSE');
    expect(adapter.saved.single['accountId'], idAcc);
    expect(adapter.saved.single['payload'], isNot(contains('Almuerzo'))); // viaja cifrado
    expect(tester.takeException(), isNull);

    // Transferencia, abono y cotización: también se proponen y se guardan al confirmar
    adapter.extras = true;
    container.invalidate(accountsProvider);
    container.invalidate(debtsProvider);
    Future<void> propose(String name, Map<String, dynamic> input, String title, String button, String path) async {
      ai.call = (name: name, input: input);
      await tester.enterText(find.byType(TextField), name);
      await tester.tap(find.byTooltip('Enviar'));
      await tester.pumpAndSettle();
      expect(find.text(title), findsOneWidget);
      expect(adapter.posts.containsKey(path), isFalse);
      await tester.ensureVisible(find.widgetWithText(FilledButton, button));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, button));
      await tester.pumpAndSettle();
      expect(adapter.posts.containsKey(path), isTrue);
      expect(tester.takeException(), isNull);
    }

    await propose('propose_transfer', {'from_account': 'Cuenta Ñ', 'to_account': 'Ahorro', 'amount': 25}, 'Transferencia · B/. 25.00', 'Guardar', 'transactions');
    expect([for (final i in adapter.posts['transactions']!['items'] as List) (i as Map)['type']], ['TRANSFER_OUT', 'TRANSFER_IN']);
    await propose('propose_debt_payment', {'debt': 'Préstamo de Ana', 'amount': 50, 'account': 'Ahorro'}, 'Abono · B/. 50.00', 'Guardar', 'payments');
    expect((adapter.posts['payments']!['transaction'] as Map)['accountId'], idSavings);

    // Negocio: bloqueado hasta activar el interruptor
    expect(ai.bodies.last, isNot(contains('"propose_document"')));
    container.read(routerProvider).push('/asistente/configurar');
    await tester.pumpAndSettle();
    final flag = find.byKey(const Key('ai-business'));
    await tester.scrollUntilVisible(flag, 200, scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(flag);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: flag, matching: find.byType(Switch)));
    await tester.pumpAndSettle();
    expect(container.read(aiSettingsProvider).value!.business, isTrue);
    container.read(routerProvider).pop();
    await tester.pumpAndSettle();
    await propose('propose_document', {'kind': 'quote', 'client': 'Ferretería Sol', 'items': [{'description': 'Pintura', 'quantity': 2, 'unit_price': 50}]}, 'Cotización · B/. 107.00', 'Guardar borrador', 'documents');
    expect(adapter.posts['documents']!['kind'], 'QUOTE');
    expect(adapter.posts['documents']!['payload'], isNot(contains('Pintura'))); // viaja cifrado

    // Historial: se guardó cifrado, se puede retomar y lo guardado no se vuelve a ofrecer
    expect(adapter.conversations.length, 2); // una antes de permitir Negocio y otra después
    expect(jsonEncode([adapter.conversations, adapter.messages]), isNot(anyOf(contains('Pintura'), contains('Cuánto gasté'))));
    await tester.tap(find.byTooltip('Historial'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('¿Cuánto gasté?'));
    await tester.pumpAndSettle();
    final restored = container.read(chatProvider).messages;
    expect([for (final m in restored.take(2)) m.text], ['¿Cuánto gasté?', 'Gastaste B/. 20.83']);
    expect(restored.expand((m) => m.drafts), isEmpty);
    expect([for (final d in restored.expand((m) => m.past)) d.status], containsAll(['saved']));
    expect(find.widgetWithText(FilledButton, 'Guardar'), findsNothing);
    await tester.enterText(find.byType(TextField), '¿Y ayer?');
    await tester.tap(find.byTooltip('Enviar'));
    await tester.pumpAndSettle();
    expect(ai.bodies.last, contains('Gastaste B/. 20.83')); // el modelo recibe lo hablado antes
    expect(adapter.conversations.length, 2); // sigue en la misma conversación
    expect(tester.takeException(), isNull);

    // Bloquear descarta los datos descifrados y vuelve a pedir la clave
    container.read(sessionProvider.notifier).lock();
    await tester.pumpAndSettle();
    expect(find.text('Hola, Ana'), findsOneWidget);
    expect(container.read(chatProvider).messages, isEmpty); // la conversación tampoco sobrevive
  });
}
