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
    case _ when key == 'GET $base/budgets' || key == 'GET $base/debts' || key == 'GET $base/goals':
      return {'items': []};
  }
  throw StateError('Ruta no simulada: $method $path');
}

/// Proveedor de IA simulado: primero pide el resumen y luego responde.
class FakeAi implements HttpClientAdapter {
  final bodies = <String>[];
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    bodies.add(jsonEncode(options.data));
    final reply = bodies.length == 1
        ? {'stop_reason': 'tool_use', 'content': [{'type': 'tool_use', 'id': 't1', 'name': 'get_overview', 'input': <String, dynamic>{}}]}
        : bodies.length == 3
            ? {'stop_reason': 'tool_use', 'content': [{'type': 'tool_use', 'id': 't2', 'name': 'propose_movement', 'input': {'kind': 'expense', 'amount': 8.5, 'description': 'Almuerzo'}}]}
            : {'stop_reason': 'end_turn', 'content': [{'type': 'text', 'text': bodies.length == 2 ? 'Gastaste B/. 20.83' : 'Revisa y guarda'}]};
    return ResponseBody.fromString(jsonEncode(reply), 200, headers: FakeAdapter._json);
  }

  @override
  void close({bool force = false}) {}
}

class FakeAdapter implements HttpClientAdapter {
  final requests = <String>[];
  final saved = <Map<String, dynamic>>[];
  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    final key = '${options.method} ${options.path}';
    requests.add(key);
    if (options.path == '/api/auth/refresh') return ResponseBody.fromString(jsonEncode({'message': 'Sesión vencida'}), 401, headers: _json);
    if (options.method == 'POST' && options.path.endsWith('/transactions')) {
      final item = ((options.data as Map)['items'] as List).single as Map<String, dynamic>;
      saved.add(item);
      return ResponseBody.fromString(jsonEncode({'items': [{...item, 'deletedAt': null, 'revision': '3'}]}), 200, headers: _json);
    }
    final r = route(options.method, options.path);
    return ResponseBody.fromString(jsonEncode(r.containsKey('_list') ? r['_list'] : r), 200, headers: _json);
  }

  static const _json = {Headers.contentTypeHeader: ['application/json']};
  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  PackageInfo.setMockInitialValues(appName: 'Commit', packageName: 'com.example.commit', version: '1.8.0', buildNumber: '10', buildSignature: '');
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
    await tester.scrollUntilVisible(find.text('Commit v1.8.0 (10)'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('Commit v1.8.0 (10)'), findsOneWidget);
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

    // Bloquear descarta los datos descifrados y vuelve a pedir la clave
    container.read(sessionProvider.notifier).lock();
    await tester.pumpAndSettle();
    expect(find.text('Hola, Ana'), findsOneWidget);
    expect(container.read(chatProvider).messages, isEmpty); // la conversación tampoco sobrevive
  });
}
