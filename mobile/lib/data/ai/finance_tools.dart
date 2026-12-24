/// Lo que el asistente puede consultar. Todo se calcula en el teléfono con los datos ya
/// descifrados; al modelo solo le llega el resultado de cada consulta. Es de solo lectura
/// y no incluye identificadores, correo ni claves.
library;

import 'dart:convert';

import '../../core/money/converter.dart';
import '../../core/money/decimal.dart';
import '../business.dart';
import '../investments.dart';
import '../models.dart';
import '../period.dart';

/// Pedido que no se puede atender (herramienta o argumento inválido): el modelo puede corregirlo.
class ToolInputException implements Exception {
  const ToolInputException(this.message);
  final String message;
  @override
  String toString() => message;
}

class ToolSpec {
  const ToolSpec(this.name, this.description, [this.properties = const {}]);
  final String name;
  final String description;
  final Map<String, Object> properties;
  Map<String, Object> get schema => {'type': 'object', 'properties': properties, 'additionalProperties': false};
}

const _date = {'type': 'string', 'description': 'Fecha YYYY-MM-DD (incluida)'};
const _type = {'type': 'string', 'enum': ['income', 'expense', 'transfer', 'adjustment', 'loan']};
const _filters = <String, Object>{
  'from': _date,
  'to': _date,
  'type': _type,
  'category': {'type': 'string', 'description': 'Nombre (o parte) de la categoría'},
  'account': {'type': 'string', 'description': 'Nombre (o parte) de la cuenta'},
  'text': {'type': 'string', 'description': 'Texto a buscar en la descripción o las notas'},
};

const financeTools = <ToolSpec>[
  ToolSpec('get_overview', 'Fecha de hoy, moneda base, cuentas con su saldo actual, categorías, resumen del mes en curso y rango de fechas con movimientos. Úsala primero.'),
  ToolSpec('search_transactions', 'Lista movimientos que cumplen los filtros, del más reciente al más antiguo, con los totales de TODOS los que coinciden.', {
    ..._filters,
    'min_amount': {'type': 'number'},
    'max_amount': {'type': 'number'},
    'sort': {'type': 'string', 'enum': ['date', 'amount']},
    'limit': {'type': 'integer', 'description': 'Máximo de filas (1 a 200, por defecto 50)'},
  }),
  ToolSpec('summarize_transactions', 'Totales en moneda base agrupados. Úsala para sumar o comparar en vez de sumar tú. Sin "type" agrupa los gastos.', {
    ..._filters,
    'group_by': {'type': 'string', 'enum': ['category', 'month', 'account', 'description']},
  }),
  ToolSpec('get_budgets', 'Presupuesto de un mes: asignado y gastado por categoría.', {
    'month': {'type': 'string', 'description': 'Mes YYYY-MM (por defecto el actual)'},
  }),
  ToolSpec('get_debts', 'Deudas: saldo, tasa, pago mínimo, día de pago y abonos.'),
  ToolSpec('get_savings_and_investments', 'Metas de ahorro, plazos fijos, inversiones y compras en cuotas.'),
  ToolSpec('get_recurring', 'Ingresos y gastos recurrentes, con la próxima fecha.'),
];

/// Consulta de Negocio: solo se ofrece si la persona lo permitió en la configuración del asistente.
const businessTools = <ToolSpec>[
  ToolSpec('get_business', 'Cotizaciones y documentos de cobro del negocio (no son facturas fiscales), con sus líneas y totales, lo pendiente por cobrar y los nombres de los clientes. Estados: DRAFT borrador, SENT emitido, ACCEPTED aceptada, REJECTED rechazada, PAID pagado, VOID anulado.', {
    'kind': {'type': 'string', 'enum': ['quote', 'invoice']},
    'status': {'type': 'string', 'enum': ['DRAFT', 'SENT', 'ACCEPTED', 'REJECTED', 'PAID', 'VOID']},
    'client': {'type': 'string', 'description': 'Nombre (o parte) del cliente'},
    'from': _date,
    'to': _date,
    'limit': {'type': 'integer', 'description': 'Máximo de documentos (1 a 100, por defecto 20)'},
  }),
];

/// Foto de los datos descifrados del hogar. Una lista nula significa que no se pudo cargar.
class FinanceData {
  const FinanceData({
    required this.baseCurrency,
    required this.today,
    required this.accounts,
    required this.categories,
    required this.transactions,
    required this.converter,
    this.budgets,
    this.debts,
    this.goals,
    this.recurring,
    this.deposits,
    this.investments,
    this.installmentPlans,
    this.allowBusiness = false,
    this.business,
  });

  final String baseCurrency;
  final String today;
  final List<Account> accounts;
  final List<Category> categories;
  final List<Transaction> transactions;
  final Converter converter;
  final List<Budget>? budgets;
  final List<Debt>? debts;
  final List<Goal>? goals;
  final List<RecurringRule>? recurring;
  final List<Deposit>? deposits;
  final Investments? investments;
  final List<InstallmentPlan>? installmentPlans;

  /// La persona permitió que la IA vea y prepare documentos de Negocio.
  final bool allowBusiness;
  final Business? business;

  String run(String name, Map<String, dynamic> input) => jsonEncode(switch (name) {
        'get_overview' => _overview(),
        'search_transactions' => _search(input),
        'summarize_transactions' => _summarize(input),
        'get_budgets' => _budgets(input),
        'get_debts' => _debts(),
        'get_savings_and_investments' => _savings(),
        'get_recurring' => _recurring(),
        'get_business' when allowBusiness => _business(input),
        _ => throw ToolInputException('Herramienta desconocida: $name'),
      });

  Account? _account(String? id) => accounts.where((a) => a.id == id).firstOrNull;
  String _accountName(String? id) => _account(id)?.name ?? '(cuenta eliminada)';
  String _categoryName(String? id) => categories.where((c) => c.id == id).firstOrNull?.name ?? 'Sin categoría';
  String _currency(Transaction t) => _account(t.accountId)?.currency ?? baseCurrency;
  String? _inBase(String amount, String from) => from == baseCurrency ? amount : converter.convert(amount, from, baseCurrency);

  static String _kind(Transaction t) {
    if (t.loanDebtId != null) return 'loan';
    return switch (t.type) {
      TxType.income => 'income',
      TxType.expense => 'expense',
      TxType.transferIn || TxType.transferOut => 'transfer',
      TxType.adjustmentIn || TxType.adjustmentOut => 'adjustment',
    };
  }

  Map<String, Object?> _overview() {
    final balances = computeBalances(accounts, transactions);
    final worth = <String>[];
    final unconverted = <String>[];
    for (final a in accounts.where((a) => !a.archived && a.includeInNetWorth)) {
      final v = _inBase(balances[a.id]!, a.currency);
      if (v == null) {
        unconverted.add(a.name);
      } else {
        worth.add(a.isLiability ? negateDecimal(v) : v);
      }
    }
    final month = summarize(transactions, DateRange.of(PlanPeriod.month, anchor: DateTime.parse(today)), (id) => _account(id)?.currency ?? '', baseCurrency, convert: converter.convert);
    final dates = [for (final t in transactions) t.date]..sort();
    return {
      'today': today,
      'base_currency': baseCurrency,
      'accounts': [
        for (final a in accounts)
          {'name': a.name, 'type': accountTypeToApi(a.type), 'currency': a.currency, 'balance': balances[a.id], if (a.isLiability) 'balance_is_debt': true, if (a.archived) 'archived': true},
      ],
      'net_worth_from_accounts': addDecimals(worth),
      if (unconverted.isNotEmpty) 'accounts_without_exchange_rate': unconverted,
      'expense_categories': [for (final c in categories) if (!c.archived && !c.isIncome) c.name],
      'income_categories': [for (final c in categories) if (!c.archived && c.isIncome) c.name],
      'current_month': {'income': month.income, 'expense': month.expense, 'borrowed': month.borrowed, 'available': month.available},
      'transactions': {'count': transactions.length, if (dates.isNotEmpty) 'first_date': dates.first, if (dates.isNotEmpty) 'last_date': dates.last},
    };
  }

  String? _str(Map<String, dynamic> input, String key) {
    final v = input[key];
    if (v == null || v == '') return null;
    if (v is! String) throw ToolInputException('"$key" debe ser texto');
    return v;
  }

  String? _day(Map<String, dynamic> input, String key) {
    final v = _str(input, key);
    if (v != null && !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(v)) throw ToolInputException('"$key" debe tener el formato YYYY-MM-DD');
    return v;
  }

  num? _num(Map<String, dynamic> input, String key) {
    final v = input[key];
    if (v == null) return null;
    if (v is! num) throw ToolInputException('"$key" debe ser un número');
    return v;
  }

  List<Transaction> _filter(Map<String, dynamic> input) {
    final from = _day(input, 'from'), to = _day(input, 'to');
    final type = _str(input, 'type');
    final category = _str(input, 'category')?.toLowerCase();
    final account = _str(input, 'account')?.toLowerCase();
    final text = _str(input, 'text')?.toLowerCase();
    final min = _num(input, 'min_amount'), max = _num(input, 'max_amount');
    return [
      for (final t in transactions)
        if ((from == null || t.date.compareTo(from) >= 0) &&
            (to == null || t.date.compareTo(to) <= 0) &&
            (type == null || _kind(t) == type) &&
            (category == null || _categoryName(t.categoryId).toLowerCase().contains(category)) &&
            (account == null || _accountName(t.accountId).toLowerCase().contains(account)) &&
            (text == null || t.description.toLowerCase().contains(text) || (t.notes?.toLowerCase().contains(text) ?? false)) &&
            (min == null || (double.tryParse(t.amount) ?? 0) >= min) &&
            (max == null || (double.tryParse(t.amount) ?? 0) <= max))
          t,
    ];
  }

  /// Totales en moneda base por tipo de movimiento (para no mezclar ingresos con gastos).
  Map<String, Object> _totals(List<Transaction> list) {
    final sums = <String, List<String>>{};
    var missing = 0;
    for (final t in list) {
      final v = _inBase(t.amount, _currency(t));
      if (v == null) {
        missing++;
      } else {
        // Una transferencia son dos patas: se separan entradas y salidas.
        final kind = _kind(t);
        (sums[kind == 'transfer' || kind == 'adjustment' ? '${kind}_${t.isInflow ? 'in' : 'out'}' : kind] ??= []).add(v);
      }
    }
    return {
      'currency': baseCurrency,
      for (final e in sums.entries) e.key: addDecimals(e.value),
      if (missing > 0) 'left_out_without_exchange_rate': missing,
    };
  }

  Map<String, Object?> _search(Map<String, dynamic> input) {
    final list = _filter(input);
    if (_str(input, 'sort') == 'amount') {
      list.sort((a, b) => compareDecimals(b.amount, a.amount));
    } else {
      list.sort((a, b) => b.date.compareTo(a.date));
    }
    final limit = (_num(input, 'limit') ?? 50).toInt().clamp(1, 200);
    return {
      'matches': list.length,
      'totals': _totals(list),
      'returned': list.length < limit ? list.length : limit,
      'transactions': [
        for (final t in list.take(limit))
          {
            'date': t.date,
            'type': _kind(t),
            'direction': t.isInflow ? 'in' : 'out',
            'amount': t.amount,
            'currency': _currency(t),
            'account': _accountName(t.accountId),
            if (t.categoryId != null) 'category': _categoryName(t.categoryId),
            'description': t.description,
            if (t.notes != null && t.notes!.isNotEmpty) 'notes': t.notes,
          },
      ],
    };
  }

  Map<String, Object?> _summarize(Map<String, dynamic> input) {
    final by = _str(input, 'group_by') ?? 'category';
    final type = _str(input, 'type') ?? 'expense';
    final String Function(Transaction) keyOf = switch (by) {
      'category' => (t) => _categoryName(t.categoryId),
      'month' => (t) => t.date.substring(0, 7),
      'account' => (t) => _accountName(t.accountId),
      'description' => (t) => t.description.trim(),
      _ => throw ToolInputException('"group_by" no válido: $by'),
    };
    final groups = <String, List<Transaction>>{};
    final list = _filter({...input, 'type': type});
    for (final t in list) {
      (groups[keyOf(t)] ??= []).add(t);
    }
    final rows = [
      for (final e in groups.entries) {'group': e.key, 'count': e.value.length, 'totals': _totals(e.value)},
    ];
    if (by == 'month') {
      rows.sort((a, b) => (a['group'] as String).compareTo(b['group'] as String));
    } else {
      double size(Map<String, Object?> r) => (r['totals'] as Map<String, Object>).values.skip(1).fold(0, (s, v) => s + (v is String ? double.parse(v) : 0));
      rows.sort((a, b) => size(b).compareTo(size(a)));
    }
    return {'type': type, 'group_by': by, 'matches': list.length, 'totals': _totals(list), 'groups': rows.take(100).toList(), if (rows.length > 100) 'groups_omitted': rows.length - 100};
  }

  static const _unavailable = 'No se pudo cargar; dilo en vez de suponer que no hay nada.';

  Map<String, Object?> _budgets(Map<String, dynamic> input) {
    if (budgets == null) return {'error': _unavailable};
    final month = _str(input, 'month') ?? today.substring(0, 7);
    final b = budgets!.where((b) => '${b.year}-${b.month.toString().padLeft(2, '0')}' == month).firstOrNull;
    if (b == null) return {'month': month, 'budget': null, 'months_with_budget': [for (final x in budgets!) '${x.year}-${x.month.toString().padLeft(2, '0')}']};
    // Igual que la pantalla de Presupuesto: gastos del mes en la moneda del presupuesto.
    final spent = <String?, List<String>>{};
    for (final t in transactions) {
      if (t.type != TxType.expense || !t.date.startsWith(month) || _account(t.accountId)?.currency != b.currency) continue;
      (spent[t.categoryId] ??= []).add(t.amount);
    }
    return {
      'month': month,
      'currency': b.currency,
      'method': b.method,
      'expected_income': b.expectedIncome,
      'items': [
        for (final i in b.items) {'category': _categoryName(i.categoryId), 'assigned': i.amount, 'spent': addDecimals(spent[i.categoryId] ?? const [])},
      ],
      'spent_outside_budget': addDecimals([for (final e in spent.entries) if (!b.items.any((i) => i.categoryId == e.key)) ...e.value]),
    };
  }

  Map<String, Object?> _debts() {
    if (debts == null) return {'error': _unavailable};
    return {
      'debts': [
        for (final d in debts!)
          {
            'name': d.name,
            'kind': d.kind,
            'status': d.status,
            'currency': d.currency,
            'original_amount': d.originalAmount,
            'balance': d.balance,
            'lender': d.lender,
            'annual_rate_fraction': d.annualRate,
            'minimum_payment': d.minimumPayment,
            'payment_day': d.paymentDay,
            'term_months': d.termMonths,
            'payments_count': d.payments.length,
            'recent_payments': [for (final p in ([...d.payments]..sort((a, b) => b.date.compareTo(a.date))).take(12)) {'date': p.date, 'amount': p.amount}],
          },
      ],
    };
  }

  Map<String, Object?> _savings() => {
        'goals': goals == null
            ? _unavailable
            : [for (final g in goals!) {'name': g.name, 'kind': g.kind, 'status': g.status, 'currency': g.currency, 'target': g.targetAmount, 'saved': g.saved, 'target_date': g.targetDate}],
        'fixed_term_deposits': deposits == null
            ? _unavailable
            : [for (final d in deposits!) {'institution': d.institution, 'status': d.status, 'currency': d.currency, 'principal': d.principal, 'annual_rate_fraction': d.annualRate, 'start': d.startDate, 'maturity': d.maturityDate}],
        'investments': investments == null
            ? _unavailable
            : [
                for (final a in investments!.assets)
                  {
                    'symbol': a.symbol,
                    'name': a.name,
                    'class': a.assetClass,
                    'currency': a.currency,
                    'last_price': investments!.lastPrice(a.id)?.price,
                    'trades': [for (final t in investments!.trades.where((t) => t.assetId == a.id)) {'date': t.date, 'type': t.type, 'quantity': t.quantity, 'unit_price': t.unitPrice, 'fees': t.fees}],
                  },
              ],
        'card_installment_purchases': installmentPlans == null
            ? _unavailable
            : [
                for (final p in installmentPlans!)
                  {
                    'card': _accountName(p.creditCardId),
                    'description': transactions.where((t) => t.id == p.transactionId).firstOrNull?.description,
                    'total': p.totalAmount,
                    'installments_count': p.installmentsCount,
                    'installments': [for (final i in p.installments) {'month': i.dueMonth.substring(0, 7), 'amount': i.amount}],
                  },
              ],
      };

  Map<String, Object?> _recurring() {
    if (recurring == null) return {'error': _unavailable};
    return {
      'rules': [
        for (final r in recurring!)
          {
            'description': r.description,
            'type': r.type,
            'amount': r.amount,
            'currency': _account(r.accountId)?.currency,
            'account': _accountName(r.accountId),
            'category': r.categoryId == null ? null : _categoryName(r.categoryId),
            'frequency': r.frequency,
            'every': r.interval,
            'next_date': r.nextRunOn,
            'active': r.active,
            'is_salary': r.isSalary,
          },
      ],
    };
  }

  Map<String, Object?> _business(Map<String, dynamic> input) {
    final biz = business;
    if (biz == null) return {'error': _unavailable};
    final kind = _str(input, 'kind');
    final status = _str(input, 'status');
    final client = _str(input, 'client')?.toLowerCase();
    final from = _day(input, 'from'), to = _day(input, 'to');
    final list = [
      for (final d in biz.documents)
        if ((kind == null || d.kind == (kind == 'quote' ? 'QUOTE' : 'INVOICE')) &&
            (status == null || d.status == status) &&
            (client == null || d.client.name.toLowerCase().contains(client)) &&
            (from == null || d.issueDate.compareTo(from) >= 0) &&
            (to == null || d.issueDate.compareTo(to) <= 0))
          d,
    ]..sort((a, b) => b.issueDate.compareTo(a.issueDate));
    final limit = (_num(input, 'limit') ?? 20).toInt().clamp(1, 100);
    Map<String, String> sumBy(bool Function(BizDoc) test) {
      final sums = <String, List<String>>{};
      for (final d in list.where(test)) {
        (sums[d.currency] ??= []).add(d.totals.total);
      }
      return {for (final e in sums.entries) e.key: addDecimals(e.value)};
    }

    return {
      'has_business_profile': biz.enabled,
      'plan_allows_creating': biz.entitled,
      'clients': [for (final c in biz.clients) c.name],
      'matches': list.length,
      // Sobre todos los que coinciden, por moneda.
      'pending_collection': sumBy((d) => !d.isQuote && d.status == 'SENT'),
      'collected': sumBy((d) => !d.isQuote && d.status == 'PAID'),
      'quotes_awaiting_answer': sumBy((d) => d.isQuote && d.status == 'SENT'),
      'documents': [
        for (final d in list.take(limit))
          {
            'kind': d.isQuote ? 'quote' : 'invoice',
            if (d.number != null) 'number': docNumber(d.number),
            'status': d.status,
            'issue_date': d.issueDate,
            if (d.dueDate != null) 'due_date': d.dueDate,
            if (d.paidAt != null) 'paid_at': d.paidAt,
            'client': d.client.name,
            'currency': d.currency,
            'total': d.totals.total,
            'items': [for (final i in d.items) {'description': i.description, 'quantity': i.quantity, 'unit_price': i.unitPrice, 'discount_pct': i.discountPct, 'tax_pct': i.taxPct}],
            if (d.notes.isNotEmpty) 'notes': d.notes,
          },
      ],
    };
  }
}
