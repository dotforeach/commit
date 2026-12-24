/// Propuestas de registro que arma el asistente. Aquí solo se validan: nada se guarda hasta que
/// la persona toca «Guardar».
library;

import '../../core/money/decimal.dart';
import '../business.dart';
import '../models.dart';
import 'finance_tools.dart';

enum DraftKind {
  expense('Gasto'),
  income('Ingreso'),
  debt('Deuda'),
  transfer('Transferencia'),
  debtPayment('Abono'),
  quote('Cotización'),
  invoice('Documento de cobro');

  const DraftKind(this.label);
  final String label;
  bool get isDocument => this == quote || this == invoice;
}

/// Contenido de una cotización o documento de cobro propuesto.
class DocDraft {
  const DocDraft({required this.clientName, required this.items, this.clientId, this.dueDate, this.notes = '', this.terms = ''});
  final String? clientId, dueDate;
  final String clientName, notes, terms;
  final List<DocItem> items;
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
    this.toAccountId,
    this.amountIn,
    this.debtId,
    this.interest,
    this.interestEstimated = false,
    this.doc,
  });

  final int id;
  final DraftKind kind;
  final String amount;
  final String date;

  /// Descripción del movimiento o nombre de la deuda.
  final String description;
  final String currency;

  /// Cuenta del movimiento (en una transferencia, la de origen); en una deuda, la cuenta donde entró
  /// el dinero (opcional).
  final String? accountId;
  final String? categoryId;
  final String? lender;
  final String debtKind;
  final DraftStatus status;

  /// Aviso después de guardar o de un fallo.
  final String? note;

  /// Transferencia: destino y lo que recibe (distinto de [amount] solo si cambia la moneda).
  final String? toAccountId;
  final String? amountIn;

  /// Abono: deuda que se paga y parte del pago que es interés.
  final String? debtId;
  final String? interest;
  final bool interestEstimated;

  /// Solo cotizaciones y documentos de cobro.
  final DocDraft? doc;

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
        toAccountId: toAccountId,
        amountIn: amountIn,
        debtId: debtId,
        interest: interest,
        interestEstimated: interestEstimated,
        doc: doc,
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
  ToolSpec('propose_transfer', 'Prepara una transferencia entre dos cuentas propias para que la persona la confirme. NO la guarda. Pagar la tarjeta de crédito desde el banco es una transferencia a la tarjeta.', {
    'from_account': {'type': 'string', 'description': 'Nombre exacto de la cuenta de donde sale'},
    'to_account': {'type': 'string', 'description': 'Nombre exacto de la cuenta que recibe'},
    'amount': _amount,
    'amount_received': {'type': 'number', 'description': 'Lo que recibe el destino; obligatorio solo si las monedas son distintas'},
    'description': _string,
    'date': _day,
  }),
  ToolSpec('propose_debt_payment', 'Prepara un abono (pago) a una deuda que ya existe para que la persona lo confirme. NO lo guarda. Registra a la vez el gasto en la cuenta. Consulta get_debts para el nombre.', {
    'debt': {'type': 'string', 'description': 'Nombre exacto de la deuda'},
    'amount': _amount,
    'account': {'type': 'string', 'description': 'Cuenta de donde sale el pago, en la moneda de la deuda'},
    'interest': {'type': 'number', 'description': 'Parte del pago que es interés; envíala solo si la persona la dice (si no, la app la estima)'},
    'date': _day,
  }),
];

/// Propuesta de documentos de Negocio: solo si la persona lo permitió.
const documentTools = <ToolSpec>[
  ToolSpec('propose_document', 'Prepara el borrador de una cotización o documento de cobro para que la persona lo confirme. NO lo guarda ni lo emite. Consulta get_business para los nombres de clientes.', {
    'kind': {'type': 'string', 'enum': ['quote', 'invoice']},
    'client': {'type': 'string', 'description': 'Nombre del cliente (guardado o nuevo)'},
    'items': {
      'type': 'array',
      'items': {
        'type': 'object',
        'properties': {
          'description': _string,
          'quantity': {'type': 'number', 'description': 'Por defecto 1'},
          'unit_price': {'type': 'number', 'description': 'Precio unitario antes de impuesto'},
          'discount_pct': {'type': 'number'},
          'tax_pct': {'type': 'number', 'description': 'Impuesto en %; omítelo para usar el del negocio'},
        },
        'required': ['description', 'unit_price'],
      },
    },
    'currency': {'type': 'string', 'description': 'Código; por defecto la moneda base'},
    'date': _day,
    'due_date': {'type': 'string', 'description': 'Vence o válida hasta (YYYY-MM-DD)'},
    'notes': _string,
    'terms': {'type': 'string', 'description': 'Condiciones; omítelas para usar las del negocio'},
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
  String? text(String key) => _text(input, key);

  if (tool == 'propose_document') return _buildDocument(id, input, data);

  final amount = parseDecimalInput('${input['amount'] ?? ''}');
  if (amount == null || compareDecimals(amount, '0') <= 0) throw const ToolInputException('Falta un monto válido, mayor que cero. Pregúntalo.');
  final date = _checkedDate(text('date') ?? data.today);

  if (tool == 'propose_transfer') {
    final open = [for (final a in data.accounts) if (!a.archived) a];
    Account find(String key, String what) => _byName(open, text(key), (a) => a.name) ?? (throw ToolInputException('Falta saber la cuenta de $what. Pregunta cuál de estas: ${open.map((a) => a.name).join(', ')}'));
    final from = find('from_account', 'origen'), to = find('to_account', 'destino');
    if (from.id == to.id) throw const ToolInputException('El origen y el destino deben ser cuentas distintas.');
    var amountIn = amount;
    if (from.currency != to.currency) {
      final received = parseDecimalInput('${input['amount_received'] ?? ''}');
      if (received == null || compareDecimals(received, '0') <= 0) throw ToolInputException('Las monedas son distintas: pregunta cuánto recibe la cuenta de destino en ${to.currency}.');
      amountIn = received;
    }
    return AiDraft(id: id, kind: DraftKind.transfer, amount: amount, amountIn: amountIn, date: date, description: text('description') ?? 'Transferencia', currency: from.currency, accountId: from.id, toAccountId: to.id);
  }

  if (tool == 'propose_debt_payment') {
    final debts = data.debts ?? (throw const ToolInputException('No se pudieron cargar las deudas.'));
    final active = [for (final d in debts) if (d.status == 'ACTIVE') d];
    final debt = _byName(active, text('debt'), (d) => d.name) ?? (throw ToolInputException(active.isEmpty ? 'No hay deudas activas.' : 'Falta saber la deuda. Pregunta cuál de estas: ${active.map((d) => d.name).join(', ')}'));
    final accounts = [for (final a in data.accounts) if (!a.archived && a.currency == debt.currency) a];
    final account = _byName(accounts, text('account'), (a) => a.name) ?? (accounts.length == 1 && text('account') == null ? accounts.first : null);
    if (account == null) throw ToolInputException('Falta saber de qué cuenta en ${debt.currency} sale. Opciones: ${accounts.map((a) => a.name).join(', ')}');
    String? interest;
    var estimated = false;
    if (input['interest'] != null) {
      interest = parseDecimalInput('${input['interest']}');
      if (interest == null || compareDecimals(interest, '0') < 0 || compareDecimals(interest, amount) > 0) throw const ToolInputException('El interés no puede ser negativo ni superar el pago.');
    } else {
      // Igual que la pantalla de pago: un mes de interés sobre el saldo, como sugerencia.
      final rate = double.tryParse(debt.annualRate ?? ''), balance = double.tryParse(debt.balance);
      final month = rate == null || balance == null ? null : (balance * rate / 12).toStringAsFixed(2);
      if (month != null && compareDecimals(month, '0') > 0 && compareDecimals(month, amount) <= 0) {
        interest = month;
        estimated = true;
      }
    }
    return AiDraft(id: id, kind: DraftKind.debtPayment, amount: amount, date: date, description: debt.name, currency: debt.currency, accountId: account.id, debtId: debt.id, interest: interest, interestEstimated: estimated);
  }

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

String? _text(Map<String, dynamic> input, String key) => input[key] is String && (input[key] as String).trim().isNotEmpty ? (input[key] as String).trim() : null;

String _checkedDate(String date) {
  final parsed = DateTime.tryParse(date);
  if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(date) || parsed == null || parsed.toIso8601String().substring(0, 10) != date) throw const ToolInputException('La fecha debe ser real y con formato YYYY-MM-DD.');
  return date;
}

AiDraft _buildDocument(int id, Map<String, dynamic> input, FinanceData data) {
  if (!data.allowBusiness) throw const ToolInputException('La persona no permitió usar los documentos de Negocio.');
  final biz = data.business ?? (throw const ToolInputException('No se pudo cargar Negocio.'));
  final issuer = biz.issuer ?? (throw const ToolInputException('Primero hay que crear el perfil del negocio en la pantalla Negocio.'));
  if (!biz.entitled) throw const ToolInputException('El plan Emprendedor no está vigente: no se pueden crear documentos.');
  final kind = switch (input['kind']) {
    'quote' => DraftKind.quote,
    'invoice' => DraftKind.invoice,
    _ => throw const ToolInputException('"kind" debe ser quote o invoice.'),
  };
  final clientText = _text(input, 'client') ?? (throw const ToolInputException('Falta el cliente. Pregúntalo.'));
  final client = _byName(biz.clients, clientText, (c) => c.name);
  final similar = [for (final c in biz.clients) if (c.name.toLowerCase().contains(clientText.toLowerCase())) c.name];
  if (client == null && similar.length > 1) throw ToolInputException('Hay varios clientes parecidos. Pregunta cuál: ${similar.join(', ')}');

  String number(Object? v, String fallback, String what, {String? max}) {
    final n = parseDecimalInput('${v ?? fallback}');
    if (n == null || compareDecimals(n, '0') < 0 || (max != null && compareDecimals(n, max) > 0)) throw ToolInputException('$what no es válido.');
    return n;
  }

  final raw = input['items'];
  if (raw is! List || raw.isEmpty) throw const ToolInputException('Falta al menos una línea con descripción y precio. Pregúntalo.');
  final items = <DocItem>[
    for (final line in raw)
      () {
        final i = line is Map ? line.cast<String, dynamic>() : const <String, dynamic>{};
        final description = _text(i, 'description') ?? (throw const ToolInputException('Cada línea necesita una descripción.'));
        if (i['unit_price'] == null) throw ToolInputException('Falta el precio de "$description". Pregúntalo.');
        final quantity = number(i['quantity'], '1', 'La cantidad');
        if (compareDecimals(quantity, '0') == 0) throw const ToolInputException('La cantidad debe ser mayor que cero.');
        return DocItem(
          description: description,
          quantity: quantity,
          unitPrice: number(i['unit_price'], '', 'El precio'),
          discountPct: number(i['discount_pct'], '0', 'El descuento', max: '100'),
          taxPct: number(i['tax_pct'], issuer.defaultTaxPct, 'El impuesto', max: '100'),
        );
      }(),
  ];
  final currency = (_text(input, 'currency') ?? data.baseCurrency).toUpperCase();
  if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency)) throw const ToolInputException('La moneda debe ser un código de 3 letras.');
  final date = _checkedDate(_text(input, 'date') ?? data.today);
  final due = _checkedDate(_text(input, 'due_date') ?? DateTime.parse('${date}T12:00:00Z').add(Duration(days: kind == DraftKind.quote ? 15 : 30)).toIso8601String().substring(0, 10));
  final total = documentTotals(items).total;
  if (compareDecimals(total, '0') <= 0) throw const ToolInputException('El total debe ser mayor que cero.');
  final doc = DocDraft(clientId: client?.id, clientName: client?.name ?? clientText, items: items, dueDate: due, notes: _text(input, 'notes') ?? '', terms: _text(input, 'terms') ?? issuer.defaultTerms);
  return AiDraft(id: id, kind: kind, amount: total, date: date, description: doc.clientName, currency: currency, doc: doc);
}
