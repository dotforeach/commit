import 'package:commit_mobile/data/backup.dart';
import 'package:flutter_test/flutter_test.dart';

const src = '0198a1b2-0000-7000-8000-0000000000aa';
const dst = '0198a1b2-0000-7000-8000-0000000000bb';
const acc = '0198a1b2-0000-7000-8000-0000000000b1';
const cat = '0198a1b2-0000-7000-8000-0000000000c1';
const sysCat = '0198a1b2-0000-7000-8000-0000000000c2';
const existingSysCat = '0198a1b2-0000-7000-8000-0000000000c9';
const user = '0198a1b2-0000-7000-8000-0000000000d1';

Map<String, dynamic> portable() => {
      'format': 'commit-backup',
      'version': 1,
      'sourceHouseholdId': src,
      'tables': {
        'accounts': [{'id': acc, 'ownerUserId': user, 'data': {'name': 'Caja'}}],
        'categories': [
          {'id': cat, 'systemKey': null, 'data': {'name': 'Café'}},
          {'id': sysCat, 'systemKey': 'debt.payments', 'data': {'name': 'Pagos'}},
        ],
        'transactions': [{'id': '0198a1b2-0000-7000-8000-0000000000e1', 'accountId': acc, 'categoryId': sysCat, 'createdById': user, 'data': {'amount': '5'}}],
      },
    };

void main() {
  test('uuid v5 del destino coincide con el de la web', () {
    final plan = planImport(portable(), {'tables': <String, dynamic>{}}, dst);
    // valor calculado con uuid v5 de la web: v5(id, hogarDestino)
    expect(plan.tables['accounts']!.single['id'], 'ab5fdde0-ee5f-5435-a47c-1dfe0ed56de2');
  });

  test('otro hogar: IDs derivados, personas intactas, categoría del sistema reutilizada', () {
    final plan = planImport(portable(), {'tables': {'categories': [{'id': existingSysCat, 'systemKey': 'debt.payments'}]}}, dst);
    final a = plan.tables['accounts']!.single;
    expect(a['id'], isNot(acc));
    expect(a['ownerUserId'], user);
    expect(plan.merged, 1);
    expect(plan.tables['categories']!.map((c) => c['data']['name']), ['Café']);
    final tx = plan.tables['transactions']!.single;
    expect(tx['accountId'], a['id']);
    expect(tx['categoryId'], existingSysCat);
    expect(tx['createdById'], user);
    // determinista: importar dos veces da los mismos IDs
    expect(planImport(portable(), {'tables': <String, dynamic>{}}, dst).tables['accounts']!.single['id'], a['id']);
  });

  test('mismo hogar: se conservan los IDs', () {
    final plan = planImport(portable(), {'tables': <String, dynamic>{}}, src);
    expect(plan.tables['accounts']!.single['id'], acc);
  });

  test('exportar e importar: el payload pasa a data y vuelve a cifrarse por fila', () {
    final raw = {'exportedAt': '2026-12-21T10:00:00Z', 'householdId': src, 'tables': {'accounts': [{'id': acc, 'name': 'x', 'payload': 'AAA', 'keyVersion': 1}]}};
    final out = toPortable(raw, (t, i, p, v) => {'t': t, 'i': i, 'p': p}, app: 'test', baseCurrency: 'USD');
    final row = (out['tables']['accounts'] as List).single as Map;
    expect(row['data'], {'t': 'accounts', 'i': acc, 'p': 'AAA'});
    expect(row.containsKey('payload'), false);
    final sealed = sealRows('accounts', [Map<String, dynamic>.from(row)], (t, i, d) => (payload: 'enc:$t:$i', keyVersion: 2));
    expect(sealed.single['payload'], 'enc:accounts:$acc');
    expect(sealed.single['keyVersion'], 2);
    expect(sealed.single.containsKey('data'), false);
  });

  test('validación del archivo', () {
    expect(() => validateBackup({'format': 'otro'}), throwsA(isA<InvalidBackupException>()));
    expect(() => validateBackup({'format': 'commit-backup', 'version': 2}), throwsA(isA<InvalidBackupException>()));
    expect(() => validateBackup({'format': 'commit-backup', 'version': 1, 'sourceHouseholdId': src, 'tables': {'desconocida': []}}), throwsA(isA<InvalidBackupException>()));
    expect(validateBackup(portable())['sourceHouseholdId'], src);
    expect(countRows(portable()).map((e) => e.$1), ['accounts', 'categories', 'transactions']);
  });
}
