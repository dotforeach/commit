import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money/decimal.dart';
import '../../data/models.dart';
import '../../data/period.dart';
import '../../state/data.dart';
import '../../ui/form_sheet.dart';
import 'debts_screen.dart';

const _kinds = ['PERSONAL_LOAN', 'MORTGAGE', 'CAR_LOAN', 'TAX', 'CREDIT_CARD_BALANCE', 'FAMILY_OR_FRIEND', 'OTHER'];
const _statuses = {'ACTIVE': 'Activa', 'PAID_OFF': 'Saldada', 'DEFAULTED': 'En mora', 'CANCELLED': 'Cancelada'};

String _dateStr(DateTime d) => todayIso(d);

/// Tasa anual en % ("12.5") → fracción decimal exacta ("0.125"): corre la coma dos lugares.
String? percentToFraction(String input) {
  final v = parseDecimalInput(input);
  if (v == null || isNegative(v)) return null;
  final parts = v.split('.');
  final digits = parts[0].padLeft(3, '0');
  final head = digits.substring(0, digits.length - 2).replaceFirst(RegExp(r'^0+(?=\d)'), '');
  final frac = ('${digits.substring(digits.length - 2)}${parts.length > 1 ? parts[1] : ''}').replaceFirst(RegExp(r'0+$'), '');
  return frac.isEmpty ? head : '$head.$frac';
}

String fractionToPercent(String? fraction) {
  if (fraction == null) return '';
  final p = (double.tryParse(fraction) ?? 0) * 100;
  return p.toStringAsFixed(4).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
}

Future<void> showDebtForm(BuildContext context, {Debt? debt}) => showFormSheet(context, DebtForm(debt: debt));

class DebtForm extends ConsumerStatefulWidget {
  const DebtForm({super.key, this.debt});
  final Debt? debt;
  @override
  ConsumerState<DebtForm> createState() => _DebtFormState();
}

class _DebtFormState extends ConsumerState<DebtForm> {
  late final _name = TextEditingController(text: widget.debt?.name);
  late final _lender = TextEditingController(text: widget.debt?.lender);
  late final _amount = TextEditingController(text: widget.debt?.originalAmount);
  late final _rate = TextEditingController(text: fractionToPercent(widget.debt?.annualRate));
  late final _min = TextEditingController(text: widget.debt?.minimumPayment);
  late final _term = TextEditingController(text: widget.debt?.termMonths?.toString());
  late final _day = TextEditingController(text: widget.debt?.paymentDay?.toString());
  late String _kind = widget.debt?.kind ?? 'PERSONAL_LOAN';
  late String _status = widget.debt?.status ?? 'ACTIVE';
  late String _currency = widget.debt?.currency ?? ref.read(repositoryProvider)!.baseCurrency;
  /// Solo al crear: cuenta donde entró la plata (null = no entró dinero ahora).
  String? _receivedIn;
  late DateTime _start = widget.debt?.startDate.isNotEmpty == true ? DateTime.parse(widget.debt!.startDate) : DateTime.now();

  @override
  void dispose() {
    for (final c in [_name, _lender, _amount, _rate, _min, _term, _day]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<String?> _save() async {
    if (_name.text.trim().isEmpty) return 'Ponle un nombre a la deuda';
    final amount = parseDecimalInput(_amount.text);
    if (amount == null || compareDecimals(amount, '0') <= 0) return 'El monto original debe ser mayor que cero';
    String? rate;
    if (_rate.text.trim().isNotEmpty) {
      rate = percentToFraction(_rate.text);
      if (rate == null) return 'La tasa anual no es válida';
    }
    String? min;
    if (_min.text.trim().isNotEmpty) {
      min = parseDecimalInput(_min.text);
      if (min == null) return 'El pago mínimo no es válido';
    }
    final term = _term.text.trim().isEmpty ? null : int.tryParse(_term.text.trim());
    if (_term.text.trim().isNotEmpty && (term == null || term < 1 || term > 600)) return 'El plazo debe estar entre 1 y 600 meses';
    final day = _day.text.trim().isEmpty ? null : int.tryParse(_day.text.trim());
    if (_day.text.trim().isNotEmpty && (day == null || day < 1 || day > 31)) return 'El día de pago debe estar entre 1 y 31';
    final old = widget.debt;
    final draft = DebtDraft(
      name: _name.text.trim(),
      kind: _kind,
      currency: _currency,
      originalAmount: amount,
      startDate: _dateStr(_start),
      lender: _lender.text.trim().isEmpty ? null : _lender.text.trim(),
      annualRate: rate,
      minimumPayment: min,
      termMonths: term,
      paymentDay: day,
      status: _status,
      accountId: old?.accountId,
      rateType: rate == null ? 'NONE' : (old == null || old.rateType == 'NONE' ? 'FIXED' : old.rateType),
      amortization: old?.amortization ?? 'FRENCH',
      indexName: old?.indexName,
      critical: old?.critical,
    );
    final repo = ref.read(repositoryProvider)!;
    if (old == null) {
      await repo.createDebt(draft, receivedIn: _receivedIn);
      ref.invalidate(transactionsProvider);
    } else {
      await repo.updateDebt(old, draft);
    }
    ref.invalidate(debtsProvider);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.debt != null;
    final currencies = ref.watch(currenciesProvider).value?.keys.toList() ?? [_currency];
    final receiving = (ref.watch(accountsProvider).value ?? const <Account>[])
        .where((a) => !a.archived && a.currency == _currency && a.type != AccountType.creditCard && a.type != AccountType.loan)
        .toList();
    return FormSheet(
      title: editing ? 'Editar deuda' : 'Nueva deuda',
      onSave: _save,
      onDelete: editing
          ? () async {
              await ref.read(repositoryProvider)!.deleteDebt(widget.debt!);
              ref.invalidate(debtsProvider);
              ref.invalidate(transactionsProvider);
            }
          : null,
      deleteConfirm: 'Se elimina la deuda y sus pagos registrados. Los movimientos se conservan.',
      children: [
        TextField(controller: _name, autofocus: !editing, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Nombre')),
        gap(),
        DropdownButtonFormField<String>(
          initialValue: _kind,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Tipo'),
          items: [for (final k in _kinds) DropdownMenuItem(value: k, child: Text(debtKindLabel(k)))],
          onChanged: (v) => setState(() => _kind = v!),
        ),
        gap(),
        TextField(controller: _lender, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Acreedor (opcional)')),
        gap(),
        Row(children: [
          Expanded(flex: 2, child: amountField(_amount, 'Monto original', prefix: _currency)),
          const SizedBox(width: 12),
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: _currency,
              decoration: const InputDecoration(labelText: 'Moneda'),
              items: [for (final c in currencies) DropdownMenuItem(value: c, child: Text(c))],
              onChanged: editing
                  ? null
                  : (v) => setState(() {
                        _currency = v!;
                        _receivedIn = null;
                      }),
            ),
          ),
        ]),
        gap(),
        if (!editing) ...[
          DropdownButtonFormField<String?>(
            key: ValueKey('received-$_currency'),
            initialValue: _receivedIn,
            isExpanded: true,
            decoration: const InputDecoration(labelText: '¿En qué cuenta recibiste el dinero?', helperText: 'Suma el monto a esa cuenta, sin contarlo como ingreso.'),
            items: [
              const DropdownMenuItem(value: null, child: Text('No recibí dinero ahora')),
              for (final a in receiving) DropdownMenuItem(value: a.id, child: Text(a.name)),
            ],
            onChanged: (v) => setState(() => _receivedIn = v),
          ),
          gap(),
        ],
        amountField(_rate, 'Tasa anual en % (opcional)'),
        gap(),
        amountField(_min, 'Pago mínimo (opcional)', prefix: _currency),
        gap(),
        Row(children: [
          Expanded(child: TextField(controller: _term, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Plazo (meses)'))),
          const SizedBox(width: 12),
          Expanded(child: TextField(controller: _day, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Día de pago'))),
        ]),
        DateField(label: 'Fecha de inicio', value: _start, onChanged: (d) => setState(() => _start = d ?? _start)),
        if (editing)
          DropdownButtonFormField<String>(
            initialValue: _status,
            decoration: const InputDecoration(labelText: 'Estado'),
            items: [for (final e in _statuses.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
            onChanged: (v) => setState(() => _status = v!),
          ),
      ],
    );
  }
}

/// Registra un pago: gasto en la cuenta de origen + pago de la deuda, con capital e interés.
Future<void> showDebtPayment(BuildContext context, Debt debt) => showFormSheet(context, DebtPaymentSheet(debt: debt));

class DebtPaymentSheet extends ConsumerStatefulWidget {
  const DebtPaymentSheet({super.key, required this.debt});
  final Debt debt;
  @override
  ConsumerState<DebtPaymentSheet> createState() => _DebtPaymentSheetState();
}

class _DebtPaymentSheetState extends ConsumerState<DebtPaymentSheet> {
  late final _amount = TextEditingController(text: widget.debt.minimumPayment);
  final _interest = TextEditingController();
  String? _accountId;
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _amount.dispose();
    _interest.dispose();
    super.dispose();
  }

  /// Interés del mes sobre el saldo (solo una sugerencia: se puede corregir).
  void _suggestInterest() {
    final rate = double.tryParse(widget.debt.annualRate ?? '');
    final balance = double.tryParse(widget.debt.balance);
    if (rate == null || balance == null || _interest.text.isNotEmpty) return;
    _interest.text = (balance * rate / 12).toStringAsFixed(2);
  }

  @override
  void initState() {
    super.initState();
    _suggestInterest();
  }

  Future<String?> _save() async {
    final amount = parseDecimalInput(_amount.text);
    if (amount == null || compareDecimals(amount, '0') <= 0) return 'Escribe el monto del pago';
    if (_accountId == null) return 'Elige la cuenta de la que sale el pago';
    String? interest;
    if (_interest.text.trim().isNotEmpty) {
      interest = parseDecimalInput(_interest.text);
      if (interest == null || isNegative(interest)) return 'El interés no es válido';
      if (compareDecimals(interest, amount) > 0) return 'El interés no puede superar el pago';
    }
    final principal = interest == null ? null : subDecimals(amount, interest);
    final repo = ref.read(repositoryProvider)!;
    final categories = ref.read(categoriesProvider).value ?? const <Category>[];
    final cat = categories.where((c) => c.systemKey == 'debt.payments').firstOrNull;
    await repo.addDebtPayment(
      widget.debt,
      date: todayIso(_date),
      accountId: _accountId!,
      categoryId: cat?.id,
      amount: amount,
      principalPart: principal,
      interestPart: interest,
      description: 'Pago de ${widget.debt.name}',
    );
    // Si ya no queda saldo, la deuda pasa a "saldada" (con la revisión nueva que dejó el pago).
    final remaining = subDecimals(widget.debt.balance, principal ?? amount);
    if (widget.debt.status == 'ACTIVE' && compareDecimals(remaining, '0') <= 0) {
      final fresh = (await repo.debts()).where((x) => x.id == widget.debt.id).firstOrNull;
      if (fresh != null) await repo.updateDebt(fresh, DebtDraft.fromDebt(fresh, status: 'PAID_OFF'));
    }
    ref.invalidate(debtsProvider);
    ref.invalidate(transactionsProvider);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final accounts = (ref.watch(accountsProvider).value ?? const <Account>[]).where((a) => !a.archived && a.currency == widget.debt.currency).toList();
    final money = ref.watch(moneyProvider);
    return FormSheet(
      title: 'Registrar pago · ${widget.debt.name}',
      onSave: _save,
      children: [
        Text('Saldo actual ${money(widget.debt.balance, widget.debt.currency)}', style: Theme.of(context).textTheme.bodyMedium),
        gap(),
        amountField(_amount, 'Monto del pago', prefix: widget.debt.currency, autofocus: true),
        gap(),
        amountField(_interest, 'De ese pago, interés (opcional)', prefix: widget.debt.currency),
        gap(),
        DropdownButtonFormField<String>(
          initialValue: _accountId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Pagar desde la cuenta'),
          items: [for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
          onChanged: (v) => setState(() => _accountId = v),
        ),
        DateField(label: 'Fecha', value: _date, onChanged: (d) => setState(() => _date = d ?? _date)),
      ],
    );
  }
}
