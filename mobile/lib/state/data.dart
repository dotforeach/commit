import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/crypto/aead.dart';
import '../core/crypto/b64.dart';
import '../core/money/converter.dart';
import '../core/money/decimal.dart';
import '../data/attachments.dart';
import '../data/business.dart';
import '../data/household_repository.dart';
import '../data/investments.dart';
import '../data/models.dart';
import 'session.dart';
import 'settings.dart';

/// Repositorio del hogar activo; nulo mientras la bóveda está bloqueada (los datos descifrados
/// no sobreviven al bloqueo: los proveedores de abajo se reconstruyen al volver a desbloquear).
final repositoryProvider = Provider<HouseholdRepository?>((ref) {
  final s = ref.watch(sessionProvider);
  if (s.status != SessionStatus.unlocked) return null;
  final h = s.me?.activeHousehold;
  if (h == null) return null;
  return HouseholdRepository(api: ref.read(apiClientProvider), vault: ref.read(vaultProvider), household: h);
});

HouseholdRepository _repo(Ref ref) {
  final r = ref.watch(repositoryProvider);
  if (r == null) throw StateError('La bóveda está bloqueada');
  return r;
}

final currenciesProvider = FutureProvider<Map<String, Currency>>((ref) async {
  final list = await _repo(ref).currencies();
  return {for (final c in list) c.code: c};
});

final accountsProvider = FutureProvider<List<Account>>((ref) => _repo(ref).accounts());
final categoriesProvider = FutureProvider<List<Category>>((ref) => _repo(ref).categories());
final transactionsProvider = FutureProvider<List<Transaction>>((ref) => _repo(ref).transactions());
final budgetsProvider = FutureProvider<List<Budget>>((ref) => _repo(ref).budgets());
final debtsProvider = FutureProvider<List<Debt>>((ref) => _repo(ref).debts());
final recurringProvider = FutureProvider<List<RecurringRule>>((ref) => _repo(ref).recurringRules());
final installmentPlansProvider = FutureProvider<List<InstallmentPlan>>((ref) => _repo(ref).installmentPlans());
final depositsProvider = FutureProvider<List<Deposit>>((ref) => _repo(ref).deposits());
final investmentsProvider = FutureProvider<Investments>((ref) => _repo(ref).investments());
final attachmentsProvider = FutureProvider<List<Attachment>>((ref) => _repo(ref).attachments());
final businessProvider = FutureProvider<Business>((ref) => _repo(ref).business());
final goalsProvider = FutureProvider<List<Goal>>((ref) => _repo(ref).goals());

/// Recarga todo lo del hogar (tras crear o borrar un movimiento, o al tirar para actualizar).
void refreshAll(WidgetRef ref) {
  for (final p in [accountsProvider, categoriesProvider, transactionsProvider, budgetsProvider, debtsProvider, goalsProvider, recurringProvider, installmentPlansProvider, depositsProvider, investmentsProvider, attachmentsProvider, converterProvider]) {
    ref.invalidate(p);
  }
}

/// Formatea un monto con la moneda del catálogo (y el redondeo de Ajustes).
class MoneyFormatter {
  const MoneyFormatter(this.currencies, {this.round = false});
  final Map<String, Currency> currencies;
  final bool round;
  String call(String amount, String code) =>
      formatMoney(amount, currencies[code] ?? Currency(code: code, symbol: code, decimals: 2), roundToInteger: round);
}

final moneyProvider = Provider<MoneyFormatter>((ref) {
  final loaded = ref.watch(currenciesProvider).value;
  return MoneyFormatter(
    loaded ?? const {'USD': Currency(code: 'USD', symbol: r'$', decimals: 2), 'PAB': Currency(code: 'PAB', symbol: 'B/.', decimals: 2)},
    round: ref.watch(settingsProvider).roundAmounts,
  );
});

/// Nombres (cifrados en el servidor) de los hogares donde la persona tiene acceso.
final householdNamesProvider = Provider<Map<String, String>>((ref) {
  final s = ref.watch(sessionProvider);
  if (s.status != SessionStatus.unlocked) return const {};
  final vault = ref.read(vaultProvider);
  final out = <String, String>{};
  for (final h in s.me!.households.where((h) => h.isActive)) {
    try {
      final key = vault.householdKey(h.id, h.keyVersion);
      final p = decryptPayload(fromBase64(h.payload), key, payloadAad('households', h.id, h.id, h.keyVersion)) as Map<String, dynamic>;
      out[h.id] = p['name'] as String;
    } catch (_) {
      out[h.id] = h.isPersonal ? 'Personal' : 'Hogar';
    }
  }
  return out;
});

/// Conversor de monedas; si no se pueden bajar las cotizaciones, solo convierte la misma moneda.
final converterProvider = FutureProvider<Converter>((ref) async {
  final repo = ref.watch(repositoryProvider);
  if (repo == null) return Converter(const []);
  try {
    return await repo.converter();
  } catch (_) {
    return Converter(const []);
  }
});
