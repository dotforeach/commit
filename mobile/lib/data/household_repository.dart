import 'dart:typed_data';

import 'package:dio/dio.dart' show FormData, MultipartFile;

import 'package:uuid/uuid.dart';

import '../core/api/api_client.dart';
import '../core/api/me.dart';
import '../core/crypto/aead.dart';
import '../core/crypto/b64.dart';
import '../core/crypto/key_vault.dart';
import '../core/money/converter.dart';
import '../core/money/decimal.dart';
import '../core/card_cycle.dart';
import '../core/recurrence.dart';
import 'attachments.dart';
import 'backup.dart';
import 'investments.dart';
import 'models.dart';

/// Datos del hogar activo. Cifra antes de enviar y descifra al recibir: el servidor solo ve
/// tipo, moneda, fechas y relaciones (ver docs/arquitectura-cifrado.md).
class HouseholdRepository {
  HouseholdRepository({required this.api, required this.vault, required this.household});
  final ApiClient api;
  final KeyVault vault;
  final MeHousehold household;
  static const _uuid = Uuid();

  String get id => household.id;
  String get baseCurrency => household.baseCurrency;
  String newId() => _uuid.v7();

  String _path(String p) => '/api/households/$id/$p';

  Uint8List get _currentKey => vault.householdKey(id, household.currentKeyVersion);

  /// Cifra el payload de una fila de `table` (base64 + versión de clave vigente).
  ({String payload, int keyVersion}) seal(String table, String rowId, Object? data) {
    final v = household.currentKeyVersion;
    final blob = encryptPayload(data, _currentKey, payloadAad(table, rowId, id, v));
    return (payload: toBase64(blob), keyVersion: v);
  }

  Map<String, dynamic> open(String table, String rowId, String payload, int keyVersion) {
    final key = vault.householdKey(id, keyVersion);
    return decryptPayload(fromBase64(payload), key, payloadAad(table, rowId, id, keyVersion)) as Map<String, dynamic>;
  }

  Future<List<Currency>> currencies() async {
    final list = await api.get('/api/currencies') as List;
    return [for (final c in list) Currency.fromJson(c as Map<String, dynamic>)];
  }

  /// Cotizaciones: públicas (del servidor) y manuales del hogar (cifradas).
  Future<Converter> converter() async {
    final quotes = <Quote>[];
    final pub = await api.get('/api/exchange-rates/latest') as Map<String, dynamic>;
    for (final r in (pub['items'] as List).cast<Map<String, dynamic>>()) {
      quotes.add(Quote(base: r['base'] as String, quote: r['quote'] as String, rateType: r['rateType'] as String, rate: double.tryParse('${r['rate']}') ?? 0, date: r['date'] as String, manual: false));
    }
    try {
      final man = await api.get(_path('exchange-rates')) as Map<String, dynamic>;
      for (final r in (man['items'] as List).cast<Map<String, dynamic>>()) {
        final p = open('household_exchange_rates', r['id'] as String, r['payload'] as String, (r['keyVersion'] as num).toInt());
        quotes.add(Quote(base: r['base'] as String, quote: r['quote'] as String, rateType: r['rateType'] as String, rate: double.tryParse('${p['rate']}') ?? 0, date: r['date'] as String, manual: true));
      }
    } on ApiException {
      // Sin cotizaciones manuales se usan solo las públicas.
    }
    return Converter(quotes, usdRateType: household.usdRateType);
  }

  /// Cotizaciones cargadas a mano por el hogar (cifradas).
  Future<List<ManualRate>> manualRates() async {
    final man = await api.get(_path('exchange-rates')) as Map<String, dynamic>;
    return [
      for (final r in (man['items'] as List).cast<Map<String, dynamic>>())
        ManualRate(id: r['id'] as String, base: r['base'] as String, quote: r['quote'] as String, rateType: r['rateType'] as String, date: '${r['date']}'.substring(0, 10), rate: '${open('household_exchange_rates', r['id'] as String, r['payload'] as String, (r['keyVersion'] as num).toInt())['rate']}'),
    ];
  }

  Future<void> addManualRate({required String base, required String quote, required String rateType, required String date, required String rate}) {
    final rowId = newId();
    final s = seal('household_exchange_rates', rowId, {'rate': rate});
    return api.post(_path('exchange-rates'), {'id': rowId, 'base': base, 'quote': quote, 'rateType': rateType, 'date': date, 'payload': s.payload, 'keyVersion': s.keyVersion});
  }

  Future<void> removeManualRate(String id) => api.delete(_path('exchange-rates/$id'));

  Future<void> setUsdRateType(String usdRateType) => api.put(_path('settings'), {'usdRateType': usdRateType});

  Future<List<Account>> accounts() async {
    final res = await api.get(_path('accounts')) as Map<String, dynamic>;
    return [
      for (final j in (res['items'] as List).cast<Map<String, dynamic>>())
        if (j['deletedAt'] == null) _account(j),
    ];
  }

  Account _account(Map<String, dynamic> j) {
    final p = open('accounts', j['id'] as String, j['payload'] as String, (j['keyVersion'] as num).toInt());
    return Account(
      id: j['id'] as String,
      type: accountTypeFrom(j['type'] as String),
      currency: j['currency'] as String,
      name: p['name'] as String,
      initialBalance: p['initialBalance'] as String,
      institution: p['institution'] as String?,
      color: p['color'] as String?,
      archived: j['archivedAt'] != null,
      includeInNetWorth: (p['includeInNetWorth'] as bool?) ?? true,
      revision: j['revision'].toString(),
      card: _card(j),
    );
  }

  CardInfo? _card(Map<String, dynamic> j) {
    final c = j['creditCard'] as Map<String, dynamic>?;
    if (c == null) return null;
    final p = open('credit_cards', j['id'] as String, c['payload'] as String, (c['keyVersion'] as num).toInt());
    return CardInfo(
      closingDay: (c['closingDay'] as num).toInt(),
      dueDay: (c['dueDay'] as num).toInt(),
      network: p['network'] as String?,
      lastFour: p['lastFour'] as String?,
      creditLimit: p['creditLimit'] as String?,
    );
  }

  Future<List<Category>> categories() async {
    final res = await api.get(_path('categories')) as Map<String, dynamic>;
    return [
      for (final j in (res['items'] as List).cast<Map<String, dynamic>>())
        () {
          final p = open('categories', j['id'] as String, j['payload'] as String, (j['keyVersion'] as num).toInt());
          return Category(
            id: j['id'] as String,
            kind: j['kind'] as String,
            name: p['name'] as String,
            icon: p['icon'] as String?,
            color: p['color'] as String?,
            parentId: j['parentId'] as String?,
            budgetGroup: j['budgetGroup'] as String?,
            systemKey: j['systemKey'] as String?,
            archived: j['archivedAt'] != null,
          );
        }(),
    ];
  }

  Transaction _tx(Map<String, dynamic> j) {
    final p = open('transactions', j['id'] as String, j['payload'] as String, (j['keyVersion'] as num).toInt());
    return Transaction(
      id: j['id'] as String,
      accountId: j['accountId'] as String,
      categoryId: j['categoryId'] as String?,
      type: txTypeFrom(j['type'] as String),
      date: j['date'] as String,
      amount: p['amount'] as String,
      description: (p['description'] as String?) ?? '',
      notes: p['notes'] as String?,
      loanDebtId: p['loanDebtId'] as String?,
      transferGroupId: j['transferGroupId'] as String?,
      debtId: j['debtId'] as String?,
      installmentPlanId: j['installmentPlanId'] as String?,
      revision: j['revision'].toString(),
    );
  }

  /// Descarga todos los movimientos (paginado por revisión) y los descifra en memoria.
  Future<List<Transaction>> transactions() async {
    final items = <String, Map<String, dynamic>>{};
    var since = '0';
    for (;;) {
      final page = await api.get(_path('transactions'), query: {'since': since, 'limit': 1000}) as Map<String, dynamic>;
      for (final j in (page['items'] as List).cast<Map<String, dynamic>>()) {
        if (j['deletedAt'] != null) {
          items.remove(j['id']);
        } else {
          items[j['id'] as String] = j;
        }
      }
      final next = page['nextSince']?.toString();
      if (page['hasMore'] != true || next == null) break;
      since = next;
    }
    return [for (final j in items.values) _tx(j)];
  }

  /// Ingreso, gasto o ajuste simple.
  Future<Transaction> createTransaction({
    required TxType type,
    required String accountId,
    required String? categoryId,
    required String date,
    required String amount,
    required String description,
    String? notes,
    String? loanDebtId,
  }) async {
    final rowId = newId();
    final sealed = seal('transactions', rowId, {'amount': amount, 'description': description, 'notes': notes, 'loanDebtId': ?loanDebtId});
    final res = await api.post(_path('transactions'), {
      'items': [
        {
          'id': rowId,
          'accountId': accountId,
          'categoryId': categoryId,
          'type': txTypeToApi(type),
          'status': 'CLEARED',
          'date': date,
          'transferGroupId': null,
          'payload': sealed.payload,
          'keyVersion': sealed.keyVersion,
        }
      ],
    }) as Map<String, dynamic>;
    return _tx((res['items'] as List).first as Map<String, dynamic>);
  }

  /// Transferencia entre cuentas: dos filas (salida y entrada) del mismo grupo.
  /// Devuelve el id de la salida (para adjuntarle el comprobante).
  Future<String> createTransfer({
    required String fromAccountId,
    required String toAccountId,
    required String date,
    required String amountOut,
    required String amountIn,
    required String description,
  }) async {
    final group = newId();
    Map<String, dynamic> leg(String type, String accountId, String amount) {
      final rowId = newId();
      final sealed = seal('transactions', rowId, {'amount': amount, 'description': description, 'notes': null});
      return {
        'id': rowId,
        'accountId': accountId,
        'categoryId': null,
        'type': type,
        'status': 'CLEARED',
        'date': date,
        'transferGroupId': group,
        'payload': sealed.payload,
        'keyVersion': sealed.keyVersion,
      };
    }

    final out = leg('TRANSFER_OUT', fromAccountId, amountOut);
    await api.post(_path('transactions'), {
      'items': [out, leg('TRANSFER_IN', toAccountId, amountIn)],
    });
    return out['id'] as String;
  }

  /// Borra un movimiento (o la transferencia entera: el servidor borra las dos patas).
  Future<void> deleteTransaction(Transaction t) => api.delete(_path('transactions/${t.id}'), query: {'expectedRevision': t.revision});

  Future<List<Budget>> budgets() async {
    final res = await api.get(_path('budgets')) as Map<String, dynamic>;
    return [
      for (final j in (res['items'] as List).cast<Map<String, dynamic>>())
        () {
          final p = open('budgets', j['id'] as String, j['payload'] as String, (j['keyVersion'] as num).toInt());
          return Budget(
            id: j['id'] as String,
            year: (j['year'] as num).toInt(),
            month: (j['month'] as num).toInt(),
            method: j['method'] as String,
            currency: j['currency'] as String,
            expectedIncome: p['expectedIncome'] as String?,
            revision: j['revision'].toString(),
            items: [
              for (final i in (j['items'] as List).cast<Map<String, dynamic>>())
                BudgetItem(
                  id: i['id'] as String,
                  categoryId: i['categoryId'] as String,
                  amount: open('budget_items', i['id'] as String, i['payload'] as String, (i['keyVersion'] as num).toInt())['amount'] as String,
                  alertThreshold: (i['alertThreshold'] as num).toInt(),
                  rollover: i['rollover'] as bool,
                ),
            ],
          );
        }(),
    ];
  }

  Future<List<Debt>> debts() async {
    final res = await api.get(_path('debts')) as Map<String, dynamic>;
    return [
      for (final j in (res['items'] as List).cast<Map<String, dynamic>>())
        () {
          final p = open('debts', j['id'] as String, j['payload'] as String, (j['keyVersion'] as num).toInt());
          return Debt(
            id: j['id'] as String,
            name: p['name'] as String,
            kind: j['kind'] as String,
            currency: j['currency'] as String,
            status: j['status'] as String,
            originalAmount: p['originalAmount'] as String,
            lender: p['lender'] as String?,
            annualRate: p['annualRate'] as String?,
            minimumPayment: p['minimumPayment'] as String?,
            paymentDay: (j['paymentDay'] as num?)?.toInt(),
            termMonths: (j['termMonths'] as num?)?.toInt(),
            revision: j['revision'].toString(),
            accountId: j['accountId'] as String?,
            rateType: j['rateType'] as String,
            amortization: j['amortization'] as String,
            startDate: j['startDate'] as String,
            indexName: p['indexName'] as String?,
            critical: p['critical'] as bool?,
            payments: [
              for (final x in (j['payments'] as List).cast<Map<String, dynamic>>())
                () {
                  final pp = open('debt_payments', x['id'] as String, x['payload'] as String, (x['keyVersion'] as num).toInt());
                  return DebtPayment(
                    id: x['id'] as String,
                    date: x['date'] as String,
                    amount: pp['amount'] as String,
                    principalPart: pp['principalPart'] as String?,
                    interestPart: pp['interestPart'] as String?,
                  );
                }(),
            ],
          );
        }(),
    ];
  }

  Future<List<Goal>> goals() async {
    final res = await api.get(_path('goals')) as Map<String, dynamic>;
    return [
      for (final j in (res['items'] as List).cast<Map<String, dynamic>>())
        () {
          final p = open('savings_goals', j['id'] as String, j['payload'] as String, (j['keyVersion'] as num).toInt());
          return Goal(
            id: j['id'] as String,
            name: p['name'] as String,
            kind: j['kind'] as String,
            currency: j['currency'] as String,
            status: j['status'] as String,
            targetAmount: p['targetAmount'] as String,
            targetDate: j['targetDate'] as String?,
            revision: j['revision'].toString(),
            accountId: j['accountId'] as String?,
            priority: (j['priority'] as num).toInt(),
            monthsOfExpenses: (p['monthsOfExpenses'] as num?)?.toInt(),
            contributions: [
              for (final c in (j['contributions'] as List).cast<Map<String, dynamic>>())
                Contribution(
                  id: c['id'] as String,
                  date: c['date'] as String,
                  amount: open('goal_contributions', c['id'] as String, c['payload'] as String, (c['keyVersion'] as num).toInt())['amount'] as String,
                ),
            ],
          );
        }(),
    ];
  }

  // ── Escrituras ──────────────────────────────────────────────────────────────

  /// Corrige un movimiento simple (las transferencias se borran y se vuelven a crear).
  Future<void> updateTransaction(
    Transaction t, {
    required TxType type,
    required String accountId,
    required String? categoryId,
    required String date,
    required String amount,
    required String description,
    String? notes,
  }) async {
    final sealed = seal('transactions', t.id, {'amount': amount, 'description': description, 'notes': notes});
    await api.put(_path('transactions'), {
      'items': [
        {
          'id': t.id,
          'expectedRevision': t.revision,
          'accountId': accountId,
          'categoryId': categoryId,
          'type': txTypeToApi(type),
          'status': 'CLEARED',
          'date': date,
          'transferGroupId': null,
          'payload': sealed.payload,
          'keyVersion': sealed.keyVersion,
        }
      ],
    });
  }

  Map<String, dynamic> _accountBody(String rowId, AccountDraft d) {
    final sealed = seal('accounts', rowId, {
      'name': d.name,
      'initialBalance': d.initialBalance,
      'institution': d.institution,
      'color': d.color,
      'icon': null,
      'includeInNetWorth': d.includeInNetWorth,
    });
    Map<String, dynamic>? card;
    if (d.type == AccountType.creditCard) {
      final c = seal('credit_cards', rowId, {'network': d.card?.network, 'lastFour': d.card?.lastFour, 'creditLimit': d.card?.creditLimit});
      card = {'closingDay': d.card?.closingDay ?? 1, 'dueDay': d.card?.dueDay ?? 15, 'payload': c.payload, 'keyVersion': c.keyVersion};
    }
    return {'ownerUserId': null, 'type': accountTypeToApi(d.type), 'currency': d.currency, 'payload': sealed.payload, 'keyVersion': sealed.keyVersion, 'creditCard': card};
  }

  Future<void> createAccount(AccountDraft d) async {
    final rowId = newId();
    await api.post(_path('accounts'), {'id': rowId, ..._accountBody(rowId, d)});
  }

  Future<void> updateAccount(Account a, AccountDraft d, {bool? archived}) =>
      api.put(_path('accounts/${a.id}'), {'expectedRevision': a.revision, 'archived': archived ?? a.archived, ..._accountBody(a.id, d)});

  Future<void> deleteAccount(Account a) => api.delete(_path('accounts/${a.id}'), query: {'expectedRevision': a.revision});

  Map<String, dynamic> _budgetBody(String rowId, BudgetDraft d, {required bool keepIds, List<BudgetItem> existing = const []}) {
    final sealed = seal('budgets', rowId, {'expectedIncome': d.expectedIncome});
    final items = <Map<String, dynamic>>[];
    for (final i in d.items) {
      final itemId = keepIds ? (existing.where((e) => e.categoryId == i.categoryId).firstOrNull?.id ?? newId()) : newId();
      final p = seal('budget_items', itemId, {'amount': i.amount});
      items.add({'id': itemId, 'categoryId': i.categoryId, 'rollover': i.rollover, 'alertThreshold': i.alertThreshold, 'payload': p.payload, 'keyVersion': p.keyVersion});
    }
    return {'method': d.method, 'currency': d.currency, 'payload': sealed.payload, 'keyVersion': sealed.keyVersion, 'items': items};
  }

  Future<void> createBudget(int year, int month, BudgetDraft d) {
    final rowId = newId();
    return api.post(_path('budgets'), {'id': rowId, 'year': year, 'month': month, ..._budgetBody(rowId, d, keepIds: false)});
  }

  Future<void> updateBudget(Budget b, BudgetDraft d) =>
      api.put(_path('budgets/${b.id}'), {'expectedRevision': b.revision, ..._budgetBody(b.id, d, keepIds: true, existing: b.items)});

  Future<void> deleteBudget(Budget b) => api.delete(_path('budgets/${b.id}'), query: {'expectedRevision': b.revision});

  Map<String, dynamic> _debtBody(String rowId, DebtDraft d) {
    final sealed = seal('debts', rowId, {
      'name': d.name,
      'lender': d.lender,
      'originalAmount': d.originalAmount,
      'annualRate': d.annualRate,
      'indexName': d.indexName,
      'minimumPayment': d.minimumPayment,
      'critical': d.critical,
    });
    return {
      'accountId': d.accountId,
      'kind': d.kind,
      'currency': d.currency,
      'rateType': d.rateType,
      'amortization': d.amortization,
      'termMonths': d.termMonths,
      'startDate': d.startDate,
      'paymentDay': d.paymentDay,
      'status': d.status,
      'payload': sealed.payload,
      'keyVersion': sealed.keyVersion,
    };
  }

  /// Crea la deuda. Con [receivedIn], además suma el monto a esa cuenta como dinero prestado (no es
  /// un ingreso); si eso falla, la deuda no queda a medias.
  Future<String> createDebt(DebtDraft d, {String? receivedIn}) async {
    final rowId = newId();
    final created = await api.post(_path('debts'), {'id': rowId, ..._debtBody(rowId, d)}) as Map<String, dynamic>;
    if (receivedIn == null) return rowId;
    try {
      await createTransaction(
        type: TxType.adjustmentIn,
        accountId: receivedIn,
        categoryId: null,
        date: d.startDate,
        amount: d.originalAmount,
        description: 'Préstamo: ${d.name}',
        loanDebtId: rowId,
      );
    } catch (_) {
      await api.delete(_path('debts/$rowId'), query: {'expectedRevision': created['revision'].toString()});
      rethrow;
    }
    return rowId;
  }

  Future<void> updateDebt(Debt debt, DebtDraft d) => api.put(_path('debts/${debt.id}'), {'expectedRevision': debt.revision, ..._debtBody(debt.id, d)});

  Future<void> deleteDebt(Debt debt) => api.delete(_path('debts/${debt.id}'), query: {'expectedRevision': debt.revision});

  /// Registra el pago: el gasto en la cuenta de origen y el pago de la deuda, juntos. Si ya no queda
  /// saldo, la deuda pasa a saldada. Devuelve el id del gasto.
  Future<String> addDebtPayment(
    Debt debt, {
    required String date,
    required String accountId,
    required String? categoryId,
    required String amount,
    required String? principalPart,
    required String? interestPart,
    required String description,
  }) async {
    final paymentId = newId();
    final txId = newId();
    final payment = seal('debt_payments', paymentId, {
      'amount': amount,
      'principalPart': principalPart,
      'interestPart': interestPart,
      'feesPart': null,
      'feciPart': null,
      'insurancePart': null,
      'deferredPart': null,
      'lateFeePart': null,
    });
    final tx = seal('transactions', txId, {'amount': amount, 'description': description, 'notes': null});
    await api.post(_path('debts/${debt.id}/payments'), {
      'id': paymentId,
      'date': date,
      'payload': payment.payload,
      'keyVersion': payment.keyVersion,
      'transaction': {'id': txId, 'accountId': accountId, 'categoryId': categoryId, 'payload': tx.payload, 'keyVersion': tx.keyVersion},
    });
    if (debt.status == 'ACTIVE' && compareDecimals(subDecimals(debt.balance, principalPart ?? amount), '0') <= 0) {
      try {
        // Con la revisión nueva que dejó el pago.
        final fresh = (await debts()).where((x) => x.id == debt.id).firstOrNull;
        if (fresh != null) await updateDebt(fresh, DebtDraft.fromDebt(fresh, status: 'PAID_OFF'));
      } catch (_) {
        // El pago ya quedó guardado: no se reporta como fallo para que no se registre dos veces.
      }
    }
    return txId;
  }

  Future<void> deleteDebtPayment(Debt debt, DebtPayment p) => api.delete(_path('debts/${debt.id}/payments/${p.id}'));

  Map<String, dynamic> _goalBody(String rowId, GoalDraft d) {
    final sealed = seal('savings_goals', rowId, {'name': d.name, 'targetAmount': d.targetAmount, 'monthsOfExpenses': d.monthsOfExpenses});
    return {
      'accountId': d.accountId,
      'kind': d.kind,
      'currency': d.currency,
      'targetDate': d.targetDate,
      'priority': d.priority,
      'status': d.status,
      'payload': sealed.payload,
      'keyVersion': sealed.keyVersion,
    };
  }

  Future<void> createGoal(GoalDraft d) {
    final rowId = newId();
    return api.post(_path('goals'), {'id': rowId, ..._goalBody(rowId, d)});
  }

  Future<void> updateGoal(Goal g, GoalDraft d) => api.put(_path('goals/${g.id}'), {'expectedRevision': g.revision, ..._goalBody(g.id, d)});

  Future<void> deleteGoal(Goal g) => api.delete(_path('goals/${g.id}'), query: {'expectedRevision': g.revision});

  /// Aporte (positivo) o retiro (negativo) de una meta.
  Future<void> contribute(Goal g, {required String amount, required String date, String? note}) {
    final rowId = newId();
    final sealed = seal('goal_contributions', rowId, {'amount': amount, 'note': note});
    return api.post(_path('goals/${g.id}/contributions'), {'id': rowId, 'date': date, 'payload': sealed.payload, 'keyVersion': sealed.keyVersion});
  }

  Future<void> deleteContribution(Goal g, Contribution c) => api.delete(_path('goals/${g.id}/contributions/${c.id}'));

  // ── Movimientos recurrentes ──
  Future<List<RecurringRule>> recurringRules() async {
    final res = await api.get(_path('recurring-rules')) as Map<String, dynamic>;
    return [
      for (final j in (res['items'] as List).cast<Map<String, dynamic>>())
        if (j['deletedAt'] == null) _rule(j),
    ];
  }

  RecurringRule _rule(Map<String, dynamic> j) {
    final p = open('recurring_rules', j['id'] as String, j['payload'] as String, (j['keyVersion'] as num).toInt());
    return RecurringRule(
      id: j['id'] as String,
      accountId: j['accountId'] as String,
      categoryId: j['categoryId'] as String?,
      type: j['type'] as String,
      frequency: j['frequency'] as String,
      interval: (j['interval'] as num).toInt(),
      dayOfMonth: (j['dayOfMonth'] as num?)?.toInt(),
      startDate: (j['startDate'] as String).substring(0, 10),
      endDate: (j['endDate'] as String?)?.substring(0, 10),
      nextRunOn: (j['nextRunOn'] as String).substring(0, 10),
      autoPost: j['autoPost'] as bool,
      isSalary: j['isSalary'] as bool,
      active: j['active'] as bool,
      amount: p['amount'] as String,
      description: p['description'] as String,
      revision: '${j['revision']}',
    );
  }

  Map<String, dynamic> _ruleBody(String rowId, RuleDraft d, String nextRunOn) {
    final sealed = seal('recurring_rules', rowId, {'amount': d.amount, 'description': d.description});
    return {
      'accountId': d.accountId,
      'categoryId': d.categoryId,
      'type': d.type,
      'frequency': d.frequency,
      'interval': d.interval,
      'dayOfMonth': d.frequency == 'MONTHLY' ? d.dayOfMonth : null,
      'startDate': d.startDate,
      'endDate': d.endDate,
      'nextRunOn': nextRunOn,
      'autoPost': d.autoPost,
      'isSalary': d.type == 'INCOME' && d.isSalary,
      'active': d.active,
      'payload': sealed.payload,
      'keyVersion': sealed.keyVersion,
    };
  }

  Future<void> createRule(RuleDraft d) {
    final rowId = newId();
    return api.post(_path('recurring-rules'), {'id': rowId, ..._ruleBody(rowId, d, firstOccurrence(d.schedule))});
  }

  /// Si cambió el calendario, se retoma desde hoy (no se cargan de golpe fechas pasadas).
  Future<void> updateRule(RecurringRule r, RuleDraft d, String today) {
    final changed = r.schedule != d.schedule;
    final next = changed ? firstOnOrAfter(d.schedule, today) : r.nextRunOn;
    return api.put(_path('recurring-rules/${r.id}'), {'expectedRevision': r.revision, ..._ruleBody(r.id, d, next)});
  }

  Future<void> deleteRule(RecurringRule r) => api.delete(_path('recurring-rules/${r.id}'), query: {'expectedRevision': r.revision});

  /// Registra (o, con [amount] nulo, omite) las ocurrencias [dates] de una regla de forma atómica.
  /// Si otro dispositivo ya las registró, el servidor responde 409.
  Future<void> postOccurrences(RecurringRule r, List<String> dates, String? amount, String nextRunOn, bool active) {
    final txs = <Map<String, dynamic>>[];
    if (amount != null) {
      for (final date in dates) {
        final txId = newId();
        final sealed = seal('transactions', txId, {'amount': amount, 'description': r.description, 'notes': null});
        txs.add({'id': txId, 'date': date, 'payload': sealed.payload, 'keyVersion': sealed.keyVersion});
      }
    }
    return api.post(_path('recurring-rules/${r.id}/occurrences'), {'expectedRevision': r.revision, 'nextRunOn': nextRunOn, 'active': active, 'transactions': txs});
  }

  // ── Compras en cuotas ──
  Future<List<InstallmentPlan>> installmentPlans() async {
    final res = await api.get(_path('installment-plans')) as Map<String, dynamic>;
    return [
      for (final j in (res['items'] as List).cast<Map<String, dynamic>>())
        if (j['deletedAt'] == null) _plan(j),
    ];
  }

  InstallmentPlan _plan(Map<String, dynamic> j) {
    final p = open('installment_plans', j['id'] as String, j['payload'] as String, (j['keyVersion'] as num).toInt());
    return InstallmentPlan(
      id: j['id'] as String,
      creditCardId: j['creditCardId'] as String,
      transactionId: j['transactionId'] as String,
      installmentsCount: (j['installmentsCount'] as num).toInt(),
      totalAmount: p['totalAmount'] as String,
      installmentAmount: p['installmentAmount'] as String,
      installments: [
        for (final i in (j['installments'] as List).cast<Map<String, dynamic>>())
          Installment(
            id: i['id'] as String,
            number: (i['number'] as num).toInt(),
            dueMonth: (i['dueMonth'] as String).substring(0, 10),
            amount: open('card_installments', i['id'] as String, i['payload'] as String, (i['keyVersion'] as num).toInt())['amount'] as String,
          ),
      ],
    );
  }

  /// Compra en cuotas: el gasto total en la tarjeta + el plan + una cuota por resumen.
  Future<void> createInstallmentPlan(Account card, {required String date, required String total, required int count, required String? categoryId, required String description}) {
    final info = card.card!;
    final planId = newId();
    final txId = newId();
    final months = installmentMonths(date, info.closingDay, count);
    final amounts = splitInstallments(total, count);
    final installments = <Map<String, dynamic>>[];
    for (var i = 0; i < count; i++) {
      final iid = newId();
      final sealed = seal('card_installments', iid, {'amount': amounts[i]});
      installments.add({'id': iid, 'number': i + 1, 'dueMonth': months[i], 'payload': sealed.payload, 'keyVersion': sealed.keyVersion});
    }
    final plan = seal('installment_plans', planId, {'totalAmount': total, 'installmentAmount': amounts.first});
    final tx = seal('transactions', txId, {'amount': total, 'description': description, 'notes': null});
    return api.post(_path('installment-plans'), {
      'id': planId,
      'creditCardId': card.id,
      'installmentsCount': count,
      'interestFree': true,
      'firstStatementOn': cycleFor(months.first.substring(0, 7), info.closingDay, info.dueDay).closing,
      'payload': plan.payload,
      'keyVersion': plan.keyVersion,
      'transaction': {'id': txId, 'categoryId': categoryId, 'date': date, 'payload': tx.payload, 'keyVersion': tx.keyVersion},
      'installments': installments,
    });
  }

  // ── Plazos fijos ──
  Future<List<Deposit>> deposits() async {
    final res = await api.get(_path('deposits')) as Map<String, dynamic>;
    return [
      for (final j in (res['items'] as List).cast<Map<String, dynamic>>())
        () {
          final p = open('fixed_term_deposits', j['id'] as String, j['payload'] as String, (j['keyVersion'] as num).toInt());
          return Deposit(
            id: j['id'] as String,
            accountId: j['accountId'] as String,
            currency: j['currency'] as String,
            rateType: j['rateType'] as String,
            startDate: (j['startDate'] as String).substring(0, 10),
            maturityDate: (j['maturityDate'] as String).substring(0, 10),
            autoRenew: j['autoRenew'] as bool,
            status: j['status'] as String,
            revision: '${j['revision']}',
            institution: p['institution'] as String,
            principal: p['principal'] as String,
            annualRate: p['annualRate'] as String,
          );
        }(),
    ];
  }

  /// Constituye el plazo fijo: el capital sale de la cuenta (ajuste, no gasto).
  Future<void> createDeposit(DepositDraft d, String description) {
    final rowId = newId();
    final txId = newId();
    final sealed = seal('fixed_term_deposits', rowId, {'institution': d.institution, 'principal': d.principal, 'annualRate': d.annualRate});
    final tx = seal('transactions', txId, {'amount': d.principal, 'description': description, 'notes': null});
    return api.post(_path('deposits'), {
      'id': rowId,
      'accountId': d.accountId,
      'currency': d.currency,
      'rateType': d.rateType,
      'startDate': d.startDate,
      'maturityDate': d.maturityDate,
      'autoRenew': d.autoRenew,
      'payload': sealed.payload,
      'keyVersion': sealed.keyVersion,
      'transaction': {'id': txId, 'categoryId': null, 'payload': tx.payload, 'keyVersion': tx.keyVersion},
    });
  }

  /// Cobro: vuelve el capital y el interés entra como ingreso.
  Future<void> collectDeposit(Deposit d, {required String date, required String interest, required String? incomeCategoryId, required String description}) {
    final pid = newId();
    final iid = newId();
    final principal = seal('transactions', pid, {'amount': d.principal, 'description': description, 'notes': null});
    final hasInterest = (double.tryParse(interest) ?? 0) > 0;
    final income = hasInterest ? seal('transactions', iid, {'amount': interest, 'description': description, 'notes': null}) : null;
    return api.post(_path('deposits/${d.id}/collect'), {
      'expectedRevision': d.revision,
      'date': date,
      'principal': {'id': pid, 'categoryId': null, 'payload': principal.payload, 'keyVersion': principal.keyVersion},
      'interest': income == null ? null : {'id': iid, 'categoryId': incomeCategoryId, 'payload': income.payload, 'keyVersion': income.keyVersion},
    });
  }

  Future<void> deleteDeposit(Deposit d) => api.delete(_path('deposits/${d.id}'), query: {'expectedRevision': d.revision});

  // ── Inversiones ──
  Future<Investments> investments() async {
    final res = await api.get(_path('investments')) as Map<String, dynamic>;
    final assets = <Asset>[];
    for (final a in (res['assets'] as List).cast<Map<String, dynamic>>()) {
      final p = a['payload'] != null ? open('assets', a['id'] as String, a['payload'] as String, (a['keyVersion'] as num).toInt()) : {'symbol': a['symbol'] ?? '', 'name': a['name'] ?? ''};
      assets.add(Asset(id: a['id'] as String, assetClass: a['assetClass'] as String, currency: a['currency'] as String, symbol: '${p['symbol']}', name: '${p['name']}'));
    }
    final prices = [
      for (final p in (res['prices'] as List).cast<Map<String, dynamic>>())
        ManualPrice(id: p['id'] as String, assetId: p['assetId'] as String, date: (p['date'] as String).substring(0, 10), price: open('manual_asset_prices', p['id'] as String, p['payload'] as String, (p['keyVersion'] as num).toInt())['price'] as String),
    ];
    final trades = <Trade>[];
    for (final t in (res['trades'] as List).cast<Map<String, dynamic>>()) {
      final p = open('investment_transactions', t['id'] as String, t['payload'] as String, (t['keyVersion'] as num).toInt());
      trades.add(Trade(id: t['id'] as String, accountId: t['accountId'] as String, assetId: t['assetId'] as String, type: t['type'] as String, date: (t['date'] as String).substring(0, 10), quantity: '${p['quantity']}', unitPrice: '${p['unitPrice']}', fees: '${p['fees']}', notes: p['notes'] as String?));
    }
    return Investments(assets, prices, trades);
  }

  Future<String> createAsset({required String assetClass, required String currency, required String symbol, required String name}) async {
    final rowId = newId();
    final sealed = seal('assets', rowId, {'symbol': symbol, 'name': name, 'market': null});
    await api.post(_path('investments/assets'), {'id': rowId, 'assetClass': assetClass, 'currency': currency, 'payload': sealed.payload, 'keyVersion': sealed.keyVersion});
    return rowId;
  }

  Future<void> addPrice(String assetId, String date, String price) {
    final rowId = newId();
    final sealed = seal('manual_asset_prices', rowId, {'price': price});
    return api.post(_path('investments/prices'), {'id': rowId, 'assetId': assetId, 'date': date, 'payload': sealed.payload, 'keyVersion': sealed.keyVersion});
  }

  /// Operación + movimiento de efectivo en la cuenta de inversión (atómicos).
  Future<void> addTrade({required String accountId, required String assetId, required String type, required String date, required String quantity, required String unitPrice, required String fees, String? notes, required String description, String? incomeCategoryId}) {
    final rowId = newId();
    final cashId = newId();
    final amount = cashAmount(type, double.parse(quantity), double.parse(unitPrice), double.parse(fees)).toString();
    final sealed = seal('investment_transactions', rowId, {'quantity': quantity, 'unitPrice': unitPrice, 'fees': fees, 'notes': notes});
    final cash = seal('transactions', cashId, {'amount': amount, 'description': description, 'notes': notes});
    final isIncome = type == 'DIVIDEND' || type == 'INTEREST';
    return api.post(_path('investments/trades'), {
      'id': rowId,
      'accountId': accountId,
      'assetId': assetId,
      'type': type,
      'date': date,
      'payload': sealed.payload,
      'keyVersion': sealed.keyVersion,
      'cash': {'id': cashId, 'categoryId': isIncome ? incomeCategoryId : null, 'payload': cash.payload, 'keyVersion': cash.keyVersion},
    });
  }

  Future<void> deleteTrade(Trade t) => api.delete(_path('investments/trades/${t.id}'));

  // ── Comprobantes ──
  Future<List<Attachment>> attachments() async {
    final res = await api.get(_path('attachments')) as Map<String, dynamic>;
    return [
      for (final j in (res['items'] as List).cast<Map<String, dynamic>>())
        () {
          final p = open('attachments', j['id'] as String, j['payload'] as String, (j['keyVersion'] as num).toInt());
          return Attachment(id: j['id'] as String, ownerId: (j['transactionId'] ?? j['debtId']) as String, keyVersion: (j['keyVersion'] as num).toInt(), name: p['name'] as String, mime: p['mime'] as String, size: (p['size'] as num).toInt());
        }(),
    ];
  }

  /// Cifra y sube un comprobante de un movimiento o de una deuda.
  Future<void> addAttachment({String? transactionId, String? debtId, required String name, required String mime, required Uint8List bytes}) async {
    assert((transactionId == null) != (debtId == null));
    final rowId = newId();
    final meta = seal('attachments', rowId, {'name': name, 'mime': mime, 'size': bytes.length});
    final content = aeadEncrypt(bytes, vault.householdKey(id, meta.keyVersion), payloadAad('attachment_files', rowId, id, meta.keyVersion));
    final form = FormData.fromMap({
      'id': rowId,
      'transactionId': ?transactionId,
      'debtId': ?debtId,
      'payload': meta.payload,
      'keyVersion': '${meta.keyVersion}',
      'file': MultipartFile.fromBytes(content, filename: rowId),
    });
    await api.postForm(_path('attachments'), form);
  }

  /// Descarga y descifra el archivo.
  Future<Uint8List> openAttachment(Attachment a) async {
    final data = await api.getBytes(_path('attachments/${a.id}/content'));
    return aeadDecrypt(data, vault.householdKey(id, a.keyVersion), payloadAad('attachment_files', a.id, id, a.keyVersion));
  }

  Future<void> deleteAttachment(Attachment a) => api.delete(_path('attachments/${a.id}'));

  // ── Respaldo ──
  Future<Map<String, dynamic>> rawBackup() async => await api.get(_path('backup')) as Map<String, dynamic>;

  /// Todos los datos del hogar, descifrados, en el formato portable de Commit.
  Future<Map<String, dynamic>> exportBackup(String appLabel) async => toPortable(await rawBackup(), (t, i, p, v) => open(t, i, p, v), app: appLabel, baseCurrency: baseCurrency);

  /// Restaura un respaldo en este hogar: crea lo que falta, sin duplicar lo existente.
  Future<({int inserted, int skipped, int merged})> importBackup(Map<String, dynamic> backup, {void Function(int done, int total)? onProgress}) async {
    const batch = 300;
    final plan = planImport(backup, await rawBackup(), id);
    final total = backupTables.fold<int>(0, (n, t) => n + (plan.tables[t.name]?.length ?? 0));
    var done = 0, inserted = 0, skipped = 0;
    for (final t in backupTables) {
      final rows = plan.tables[t.name] ?? const <Map<String, dynamic>>[];
      for (var i = 0; i < rows.length; i += batch) {
        final sealed = sealRows(t.name, rows.sublist(i, i + batch > rows.length ? rows.length : i + batch), seal);
        final r = await api.post(_path('backup/restore'), {'table': t.name, 'rows': sealed}) as Map<String, dynamic>;
        inserted += (r['inserted'] as num).toInt();
        skipped += (r['skipped'] as num).toInt();
        done += sealed.length;
        onProgress?.call(done, total);
      }
    }
    return (inserted: inserted, skipped: skipped, merged: plan.merged);
  }

  // ── Miembros e invitaciones ──
  Future<List<Member>> members() async {
    final res = await api.get(_path('members')) as Map<String, dynamic>;
    return [for (final j in (res['items'] as List).cast<Map<String, dynamic>>()) Member.fromJson(j)];
  }

  Future<List<Invitation>> invitations() async {
    final res = await api.get(_path('invitations')) as Map<String, dynamic>;
    return [for (final j in (res['items'] as List).cast<Map<String, dynamic>>()) Invitation(id: j['id'] as String, email: j['email'] as String?, username: j['username'] as String?, role: j['role'] as String, expiresAt: '${j['expiresAt']}')];
  }

  /// Invita por email (devuelve el token del link, que solo existe en esta respuesta) o por @usuario (devuelve null).
  Future<String?> invite({String? email, String? username, required String role}) async {
    final res = await api.post(_path('invitations'), {'email': ?email, 'username': ?username, 'role': role}) as Map<String, dynamic>;
    return email == null ? null : res['token'] as String?;
  }

  Future<void> revokeInvitation(String id) => api.delete(_path('invitations/$id'));

  /// Da acceso: envuelve todas las versiones de la clave del hogar para la persona (verificando su clave X-Wing).
  Future<void> grantAccess(Member m) => api.post(_path('members/${m.userId}/key'), {'keys': vault.wrapAllVersionsFor(id, m.recipient)});

  Future<void> setMemberRole(Member m, String role) => api.put(_path('members/${m.userId}'), {'role': role});

  /// Quita a la persona y rota la clave del hogar: lo nuevo ya no lo puede leer.
  Future<void> removeMember(Member m) async {
    await api.delete(_path('members/${m.userId}'));
    await rotateKey();
  }

  Future<void> rotateKey() async {
    final active = (await members()).where((m) => m.status == 'ACTIVE' && m.publicKey != null).toList();
    final body = vault.rotationFor(id, household.currentKeyVersion + 1, [for (final m in active) m.recipient]);
    await api.post(_path('keys/rotate'), body);
  }

  Future<void> leave(String myUserId) => api.delete(_path('members/$myUserId'));
}

class Member {
  const Member({required this.userId, required this.email, required this.username, required this.displayName, required this.role, required this.status, required this.publicKey, required this.signingPublicKey, required this.userKeyVersion, required this.pqPublicKey, required this.pqPublicKeySignature, required this.pqComplete});
  factory Member.fromJson(Map<String, dynamic> j) => Member(
        userId: j['userId'] as String,
        email: j['email'] as String,
        username: j['username'] as String?,
        displayName: j['displayName'] as String,
        role: j['role'] as String,
        status: j['status'] as String,
        publicKey: j['publicKey'] as String?,
        signingPublicKey: j['signingPublicKey'] as String?,
        userKeyVersion: (j['userKeyVersion'] as num?)?.toInt(),
        pqPublicKey: j['pqPublicKey'] as String?,
        pqPublicKeySignature: j['pqPublicKeySignature'] as String?,
        pqComplete: j['pqComplete'] as bool? ?? false,
      );
  final String userId;
  final String email;
  final String? username;
  final String displayName;
  final String role;
  final String status; // PENDING_KEY | ACTIVE
  final String? publicKey;
  final String? signingPublicKey;
  final int? userKeyVersion;
  final String? pqPublicKey;
  final String? pqPublicKeySignature;
  final bool pqComplete;

  String? get fingerprint => publicKey != null && signingPublicKey != null ? keyFingerprint(fromBase64(publicKey!), fromBase64(signingPublicKey!)) : null;

  WrapRecipient get recipient {
    if (publicKey == null || signingPublicKey == null) throw const CryptoException('La persona no tiene claves');
    return WrapRecipient(
      userId: userId,
      publicKey: fromBase64(publicKey!),
      signingPublicKey: fromBase64(signingPublicKey!),
      userKeyVersion: userKeyVersion ?? 1,
      pqPublicKey: pqPublicKey == null ? null : fromBase64(pqPublicKey!),
      pqPublicKeySignature: pqPublicKeySignature == null ? null : fromBase64(pqPublicKeySignature!),
      pqComplete: pqComplete,
    );
  }
}

class Invitation {
  const Invitation({required this.id, required this.email, required this.username, required this.role, required this.expiresAt});
  final String id;
  final String? email;
  final String? username;
  final String role;
  final String expiresAt;
}

/// "@ana", "ana" → nombre de usuario; algo con @ en medio → email.
({String? email, String? username})? parseInvitee(String raw) {
  final v = raw.trim();
  if (RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(v)) return (email: v.toLowerCase(), username: null);
  final u = v.replaceFirst(RegExp(r'^@'), '').toLowerCase();
  return RegExp(r'^[a-z0-9_.]{3,20}$').hasMatch(u) ? (email: null, username: u) : null;
}

class ManualRate {
  const ManualRate({required this.id, required this.base, required this.quote, required this.rateType, required this.date, required this.rate});
  final String id, base, quote, rateType, date, rate;
}
