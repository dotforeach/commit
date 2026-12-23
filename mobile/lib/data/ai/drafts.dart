/// Propuestas de registro que arma el asistente. Aquí solo se validan: nada se guarda hasta que
/// la persona toca «Guardar».
library;

import '../../core/money/decimal.dart';
import '../models.dart';
import 'finance_tools.dart';

enum DraftKind {
  expense('Gasto'),
  income('Ingreso'),
  debt('Deuda');

  const DraftKind(this.label);
  final String label;
}

enum DraftStatus { pending, saving, saved, discarded }

const debtKinds = ['PERSONAL_LOAN', 'FAMILY_OR_FRIEND', 'CREDIT_CARD_BALANCE', 'CAR_LOAN', 'MORTGAGE', 'TAX', 'OTHER'];

class AiDraft {
  const AiDraft({
    required this.id,
    required this.kind,
    required this.amount,
    required this.date,
    required this.description,
    required this.currency,
    this.accountId,
    this.categoryId,
    this.lender,
    this.debtKind = 'PERSONAL_LOAN',
    this.status = DraftStatus.pending,
    this.note,
  });

  final int id;
  final DraftKind kind;
  final String amount;
  final String date;

  /// Descripción del movimiento o nombre de la deuda.
  final String description;
  final String currency;

  /// Cuenta del movimiento; en una deuda, la cuenta donde entró el dinero (opcional).
  final String? accountId;
  final String? categoryId;
  final String? lender;
  final String debtKind;
  final DraftStatus status;

  /// Aviso después de guardar o de un fallo.
  final String? note;

  AiDraft copyWith({String? amount, String? date, String? description, String? currency, String? accountId, String? categoryId, bool clearCategory = false, DraftStatus? status, String? note}) => AiDraft(
        id: id,
        kind: kind,
        amount: amount ?? this.amount,
        date: date ?? this.date,
        description: description ?? this.description,
        currency: currency ?? this.currency,
        accountId: accountId ?? this.accountId,
        categoryId: clearCategory ? null : categoryId ?? this.categoryId,
        lender: lender,
        debtKind: debtKind,
        status: status ?? this.status,
        note: note,
      );
}

const _day = {'type': 'string', 'description': 'Fecha YYYY-MM-DD; por defecto hoy'};
const _amount = {'type': 'number', 'description': 'Monto positivo'};
const _string = {'type': 'string'};

/// Herramientas para proponer registros (solo para quien puede escribir en el hogar).
const proposalTools = <ToolSpec>[
  ToolSpec('propose_movement', 'Prepara un gasto o un ingreso para que la persona lo confirme. NO lo guarda. Un pago ya hecho con dinero o tarjeta propia es un gasto, no una deuda.', {
    'kind': {'type': 'string', 'enum': ['expense', 'income']},
    'amount': _amount,
    'account': {'type': 'string', 'description': 'Nombre exacto de la cuenta. Si hay varias posibles y no se sabe cuál, pregunta antes.'},
    'category': {'type': 'string', 'description': 'Nombre de una categoría existente'},
    'description': _string,
    'date': _day,
  }),
  ToolSpec('propose_debt', 'Prepara una deuda nueva (dinero que se debe, p. ej. un préstamo) para que la persona la confirme. NO la guarda.', {
    'name': _string,
    'amount': _amount,
    'lender': {'type': 'string', 'description': 'A quién se le debe'},
    'debt_kind': {'type': 'string', 'enum': debtKinds},
    'currency': {'type': 'string', 'description': 'Código, p. ej. PAB; por defecto la moneda base'},
    'received_in': {'type': 'string', 'description': 'Cuenta donde entró el dinero prestado, solo si entró ahora'},
    'date': _day,
  }),
];

/// Cuenta a la que se puede cargar un movimiento de este tipo.
bool accountAllows(Account a, DraftKind kind) => !a.archived && a.type != AccountType.loan && (kind == DraftKind.expense || a.type != AccountType.creditCard);

T? _byName<T>(List<T> items, String? wanted, String Function(T) nameOf) {
  if (wanted == null || wanted.trim().isEmpty) return null;
  final w = wanted.trim().toLowerCase();
  final exact = items.where((i) => nameOf(i).toLowerCase() == w).toList();
  if (exact.length == 1) return exact.first;
  final partial = items.where((i) => nameOf(i).toLowerCase().contains(w)).toList();
  return partial.length == 1 ? partial.first : null;
}

/// Convierte la llamada del modelo en una propuesta válida, o explica qué falta para que la corrija.
AiDraft buildDraft(int id, String tool, Map<String, dynamic> input, FinanceData data) {
  String? text(String key) => input[key] is String && (input[key] as String).trim().isNotEmpty ? (input[key] as String).trim() : null;

  final amount = parseDecimalInput('${input['amount'] ?? ''}');
  if (amount == null || compareDecimals(amount, '0') <= 0) throw const ToolInputException('Falta un monto válido, mayor que cero. Pregúntalo.');
  final date = text('date') ?? data.today;
  final parsed = DateTime.tryParse(date);
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) || parsed == null || parsed.toIso8601String().substring(0, 10) != date) throw const ToolInputException('La fecha debe ser real y con formato YYYY-MM-DD.');

  if (tool == 'propose_debt') {
    final name = text('name') ?? (throw const ToolInputException('Falta el nombre de la deuda.'));
    final currency = (text('currency') ?? data.baseCurrency).toUpperCase();
    if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) throw const ToolInputException('La moneda debe ser un código de 3 letras.');
    String? receivedIn;
    if (text('received_in') != null) {
      final options = [for (final a in data.accounts) if (accountAllows(a, DraftKind.income) && a.currency == currency) a];
      receivedIn = (_byName(options, text('received_in'), (a) => a.name) ?? (throw ToolInputException('No hay una cuenta única en $currency con ese nombre. Opciones: ${options.map((a) => a.name).join(', ')}'))).id;
    }
    final kind = text('debt_kind');
    return AiDraft(id: id, kind: DraftKind.debt, amount: amount, date: date, description: name, currency: currency, accountId: receivedIn, lender: text('lender'), debtKind: debtKinds.contains(kind) ? kind! : 'PERSONAL_LOAN');
  }

  final kind = switch (input['kind']) {
    'expense' => DraftKind.expense,
    'income' => DraftKind.income,
    _ => throw const ToolInputException('"kind" debe ser expense o income.'),
  };
  final accounts = [for (final a in data.accounts) if (accountAllows(a, kind)) a];
  final account = _byName(accounts, text('account'), (a) => a.name) ?? (accounts.length == 1 && text('account') == null ? accounts.first : null);
  if (account == null) throw ToolInputException('Falta saber la cuenta. Pregunta cuál de estas: ${accounts.map((a) => a.name).join(', ')}');
  final categories = [for (final c in data.categories) if (!c.archived && c.isIncome == (kind == DraftKind.income)) c];
  final category = _byName(categories, text('category'), (c) => c.name);
  if (category == null && text('category') != null) throw ToolInputException('No existe esa categoría. Usa una de: ${categories.map((c) => c.name).join(', ')}');
  return AiDraft(id: id, kind: kind, amount: amount, date: date, description: text('description') ?? category?.name ?? kind.label, currency: account.currency, accountId: account.id, categoryId: category?.id);
}
