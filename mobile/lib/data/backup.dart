/// Respaldo portable de Commit (mismo formato que la web: `commit-backup` v1). El servidor entrega las
/// filas del hogar CIFRADAS; acá se descifra el `payload` de cada una (`data`) para exportar y, al importar,
/// se vuelve a cifrar con la clave del hogar destino. Funciones puras: se prueban sin red.
library;

import 'package:uuid/uuid.dart';

class BackupTable {
  const BackupTable(this.name, this.id, [this.users = const []]);
  final String name;
  final String id;
  final List<String> users;
}

/// Tablas en orden de dependencias, con su columna de identidad y columnas de personas.
const backupTables = [
  BackupTable('accounts', 'id', ['ownerUserId']),
  BackupTable('credit_cards', 'accountId'),
  BackupTable('credit_card_statements', 'id'),
  BackupTable('categories', 'id'),
  BackupTable('assets', 'id'),
  BackupTable('manual_asset_prices', 'id'),
  BackupTable('household_exchange_rates', 'id'),
  BackupTable('recurring_rules', 'id'),
  BackupTable('transactions', 'id', ['createdById']),
  BackupTable('transaction_splits', 'id', ['userId']),
  BackupTable('budgets', 'id'),
  BackupTable('budget_items', 'id'),
  BackupTable('debts', 'id'),
  BackupTable('debt_payments', 'id'),
  BackupTable('installment_plans', 'id'),
  BackupTable('card_installments', 'id'),
  BackupTable('savings_goals', 'id'),
  BackupTable('goal_contributions', 'id'),
  BackupTable('investment_transactions', 'id'),
  BackupTable('fixed_term_deposits', 'id'),
  BackupTable('financial_health_scores', 'id'),
  BackupTable('milestone_completions', 'id'),
  BackupTable('net_worth_snapshots', 'id'),
  BackupTable('reminders', 'id', ['createdById']),
];
final _byName = {for (final t in backupTables) t.name: t};

typedef BackupRow = Map<String, dynamic>;
typedef Opener = Object? Function(String table, String id, String payload, int keyVersion);
typedef Sealer = ({String payload, int keyVersion}) Function(String table, String id, Object? data);

class InvalidBackupException implements Exception {
  const InvalidBackupException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// Exportar: cada `payload` cifrado pasa a `data` legible.
Map<String, dynamic> toPortable(Map<String, dynamic> raw, Opener open, {required String app, required String baseCurrency}) {
  final rawTables = (raw['tables'] as Map).cast<String, dynamic>();
  final tables = <String, List<BackupRow>>{};
  for (final t in backupTables) {
    tables[t.name] = [
      for (final r in ((rawTables[t.name] as List?) ?? const []).cast<BackupRow>())
        () {
          final plain = BackupRow.of(r)
            ..remove('payload')
            ..remove('keyVersion');
          return {...plain, 'data': open(t.name, plain[t.id] as String, r['payload'] as String, (r['keyVersion'] as num).toInt())};
        }(),
    ];
  }
  return {'format': 'commit-backup', 'version': 1, 'app': app, 'exportedAt': raw['exportedAt'], 'sourceHouseholdId': raw['householdId'], 'baseCurrency': baseCurrency, 'tables': tables};
}

/// Comprueba que sea un respaldo de Commit que esta versión entiende.
Map<String, dynamic> validateBackup(Object? json) {
  if (json is! Map || json['format'] != 'commit-backup') throw const InvalidBackupException('Ese archivo no es un respaldo de Commit.');
  if (json['version'] != 1) throw const InvalidBackupException('Ese respaldo es de una versión que esta app no entiende.');
  final tables = json['tables'];
  if (json['sourceHouseholdId'] is! String || tables is! Map) throw const InvalidBackupException('Ese archivo no es un respaldo de Commit.');
  for (final e in tables.entries) {
    final t = _byName[e.key];
    if (t == null || e.value is! List) throw const InvalidBackupException('Ese archivo no es un respaldo de Commit.');
    for (final r in e.value as List) {
      if (r is! Map || r[t.id] is! String || !r.containsKey('data')) throw const InvalidBackupException('Ese archivo no es un respaldo de Commit.');
    }
  }
  return json.cast<String, dynamic>();
}

final _uuidRe = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$', caseSensitive: false);
String _day(Object? iso) => '${iso ?? ''}'.length >= 10 ? '$iso'.substring(0, 10) : '${iso ?? ''}';

/// Prepara la importación al hogar [targetHouseholdId], que ya tiene [existing] (su respaldo crudo).
///
/// - Mismo hogar: se conservan los IDs (lo que ya existe se omite en el servidor).
/// - Otro hogar: cada ID pasa a un UUID v5 derivado del original y del hogar destino (determinista:
///   importar dos veces no duplica).
/// - Lo que el destino ya tiene por clave natural se reutiliza: categorías del sistema (por `systemKey`),
///   presupuestos (por año y mes) y resúmenes de tarjeta (por tarjeta y cierre).
({Map<String, List<BackupRow>> tables, int merged}) planImport(Map<String, dynamic> backup, Map<String, dynamic> existing, String targetHouseholdId) {
  final same = backup['sourceHouseholdId'] == targetHouseholdId;
  final bt = (backup['tables'] as Map).cast<String, dynamic>();
  final ex = (existing['tables'] as Map).cast<String, dynamic>();
  List<BackupRow> rowsOf(Map<String, dynamic> m, String name) => ((m[name] as List?) ?? const []).cast<BackupRow>();
  final exported = <String>{for (final t in backupTables) for (final r in rowsOf(bt, t.name)) r[t.id] as String};
  const uuid = Uuid();
  String base(String id) => same ? id : uuid.v5(targetHouseholdId, id);

  final reuse = <String, String>{};
  final bySystemKey = {for (final c in rowsOf(ex, 'categories').where((c) => c['systemKey'] != null)) c['systemKey'] as String: c['id'] as String};
  for (final c in rowsOf(bt, 'categories')) {
    final hit = c['systemKey'] == null ? null : bySystemKey[c['systemKey']];
    if (hit != null) reuse[c['id'] as String] = hit;
  }
  final byMonth = {for (final b in rowsOf(ex, 'budgets')) '${b['year']}-${b['month']}': b['id'] as String};
  for (final b in rowsOf(bt, 'budgets')) {
    final hit = byMonth['${b['year']}-${b['month']}'];
    if (hit != null) reuse[b['id'] as String] = hit;
  }
  String mapId(String v) => reuse[v] ?? (exported.contains(v) ? base(v) : v);
  final byStatement = {for (final s in rowsOf(ex, 'credit_card_statements')) '${s['creditCardId']}|${_day(s['closingDate'])}': s['id'] as String};
  for (final s in rowsOf(bt, 'credit_card_statements')) {
    final hit = byStatement['${mapId(s['creditCardId'] as String)}|${_day(s['closingDate'])}'];
    if (hit != null) reuse[s['id'] as String] = hit;
  }

  final tables = <String, List<BackupRow>>{};
  var merged = 0;
  for (final t in backupTables) {
    tables[t.name] = [];
    for (final row in rowsOf(bt, t.name)) {
      if (reuse.containsKey(row[t.id]) && const ['categories', 'budgets', 'credit_card_statements'].contains(t.name)) {
        merged++;
        continue; // el destino ya lo tiene: solo se reescriben las referencias
      }
      final out = <String, dynamic>{'data': row['data']};
      for (final e in row.entries) {
        if (e.key == 'data') continue;
        final v = e.value;
        out[e.key] = v is String && _uuidRe.hasMatch(v) && !t.users.contains(e.key) ? mapId(v) : v;
      }
      tables[t.name]!.add(out);
    }
  }
  return (tables: tables, merged: merged);
}

/// Cifra cada fila con la clave del hogar destino (el ID de la fila va como dato asociado).
List<BackupRow> sealRows(String table, List<BackupRow> rows, Sealer seal) {
  final idCol = _byName[table]!.id;
  return [
    for (final r in rows)
      () {
        final plain = BackupRow.of(r)..remove('data');
        final s = seal(table, plain[idCol] as String, r['data']);
        return {...plain, 'payload': s.payload, 'keyVersion': s.keyVersion};
      }(),
  ];
}

/// Cantidad de filas por tabla (para el resumen antes de importar).
List<(String, int)> countRows(Map<String, dynamic> b) {
  final t = (b['tables'] as Map).cast<String, dynamic>();
  return [
    for (final bt in backupTables)
      if (((t[bt.name] as List?)?.length ?? 0) > 0) (bt.name, (t[bt.name] as List).length),
  ];
}
