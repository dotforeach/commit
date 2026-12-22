import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money/decimal.dart';
import '../../data/models.dart';
import '../../data/period.dart';
import '../../state/data.dart';
import '../../ui/form_sheet.dart';
import 'savings_screen.dart';

const _kinds = ['SAVINGS_GOAL', 'EMERGENCY_FUND', 'RETIREMENT'];
const _statuses = {'ACTIVE': 'Activa', 'ACHIEVED': 'Lograda', 'PAUSED': 'Pausada', 'CANCELLED': 'Cancelada'};

Future<void> showGoalForm(BuildContext context, {Goal? goal}) => showFormSheet(context, GoalForm(goal: goal));

class GoalForm extends ConsumerStatefulWidget {
  const GoalForm({super.key, this.goal});
  final Goal? goal;
  @override
  ConsumerState<GoalForm> createState() => _GoalFormState();
}

class _GoalFormState extends ConsumerState<GoalForm> {
  late final _name = TextEditingController(text: widget.goal?.name);
  late final _target = TextEditingController(text: widget.goal?.targetAmount);
  late String _kind = widget.goal?.kind ?? 'SAVINGS_GOAL';
  late String _status = widget.goal?.status ?? 'ACTIVE';
  late String _currency = widget.goal?.currency ?? ref.read(repositoryProvider)!.baseCurrency;
  late DateTime? _date = widget.goal?.targetDate == null ? null : DateTime.parse(widget.goal!.targetDate!);

  @override
  void dispose() {
    _name.dispose();
    _target.dispose();
    super.dispose();
  }

  Future<String?> _save() async {
    if (_name.text.trim().isEmpty) return 'Ponle un nombre a la meta';
    final target = parseDecimalInput(_target.text);
    if (target == null || compareDecimals(target, '0') <= 0) return 'La meta debe ser un monto mayor que cero';
    final g = widget.goal;
    final draft = GoalDraft(
      name: _name.text.trim(),
      kind: _kind,
      currency: _currency,
      targetAmount: target,
      targetDate: _date == null ? null : todayIso(_date),
      status: _status,
      priority: g?.priority ?? 50,
      accountId: g?.accountId,
      monthsOfExpenses: g?.monthsOfExpenses,
    );
    final repo = ref.read(repositoryProvider)!;
    if (g == null) {
      await repo.createGoal(draft);
    } else {
      await repo.updateGoal(g, draft);
    }
    ref.invalidate(goalsProvider);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.goal != null;
    final currencies = ref.watch(currenciesProvider).value?.keys.toList() ?? [_currency];
    return FormSheet(
      title: editing ? 'Editar meta' : 'Nueva meta',
      onSave: _save,
      onDelete: editing
          ? () async {
              await ref.read(repositoryProvider)!.deleteGoal(widget.goal!);
              ref.invalidate(goalsProvider);
            }
          : null,
      deleteConfirm: 'Se elimina la meta y sus aportes.',
      children: [
        TextField(controller: _name, autofocus: !editing, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Nombre')),
        gap(),
        DropdownButtonFormField<String>(
          initialValue: _kind,
          decoration: const InputDecoration(labelText: 'Tipo'),
          items: [for (final k in _kinds) DropdownMenuItem(value: k, child: Text(goalKindLabel(k)))],
          onChanged: (v) => setState(() => _kind = v!),
        ),
        gap(),
        Row(children: [
          Expanded(flex: 2, child: amountField(_target, 'Monto a juntar', prefix: _currency)),
          const SizedBox(width: 12),
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: _currency,
              decoration: const InputDecoration(labelText: 'Moneda'),
              items: [for (final c in currencies) DropdownMenuItem(value: c, child: Text(c))],
              onChanged: editing ? null : (v) => setState(() => _currency = v!),
            ),
          ),
        ]),
        DateField(label: 'Fecha objetivo (opcional)', value: _date, clearable: true, onChanged: (d) => setState(() => _date = d)),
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

/// Aporte o retiro de una meta.
Future<void> showContribution(BuildContext context, Goal goal) => showFormSheet(context, ContributionSheet(goal: goal));

class ContributionSheet extends ConsumerStatefulWidget {
  const ContributionSheet({super.key, required this.goal});
  final Goal goal;
  @override
  ConsumerState<ContributionSheet> createState() => _ContributionSheetState();
}

class _ContributionSheetState extends ConsumerState<ContributionSheet> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  bool _withdraw = false;
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<String?> _save() async {
    final v = parseDecimalInput(_amount.text);
    if (v == null || compareDecimals(v, '0') <= 0) return 'Escribe un monto mayor que cero';
    final amount = _withdraw ? negateDecimal(v) : v;
    if (_withdraw && compareDecimals(v, widget.goal.saved) > 0) return 'No puedes retirar más de lo ahorrado';
    await ref.read(repositoryProvider)!.contribute(widget.goal, amount: amount, date: todayIso(_date), note: _note.text.trim().isEmpty ? null : _note.text.trim());
    ref.invalidate(goalsProvider);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final money = ref.watch(moneyProvider);
    return FormSheet(
      title: widget.goal.name,
      onSave: _save,
      saveLabel: _withdraw ? 'Retirar' : 'Aportar',
      children: [
        Text('Llevas ${money(widget.goal.saved, widget.goal.currency)} de ${money(widget.goal.targetAmount, widget.goal.currency)}'),
        gap(),
        SegmentedButton<bool>(
          segments: const [ButtonSegment(value: false, label: Text('Aportar')), ButtonSegment(value: true, label: Text('Retirar'))],
          selected: {_withdraw},
          onSelectionChanged: (s) => setState(() => _withdraw = s.first),
        ),
        gap(16),
        amountField(_amount, 'Monto', prefix: widget.goal.currency, autofocus: true),
        gap(),
        TextField(controller: _note, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Nota (opcional)')),
        DateField(label: 'Fecha', value: _date, onChanged: (d) => setState(() => _date = d ?? _date)),
      ],
    );
  }
}
