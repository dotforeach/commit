import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../core/money/decimal.dart';
import '../../core/recurrence.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models.dart';
import '../../data/period.dart';
import '../../state/data.dart';
import '../../ui/category_style.dart';
import '../../ui/form_sheet.dart';
import '../../ui/widgets.dart';

const _freqLabels = {'DAILY': 'Diaria', 'WEEKLY': 'Semanal', 'MONTHLY': 'Mensual', 'YEARLY': 'Anual'};

String frequencyText(RecurringRule r) {
  final every = r.interval == 1 ? '' : 'cada ${r.interval} ';
  return switch (r.frequency) {
    'DAILY' => r.interval == 1 ? 'Todos los días' : 'Cada ${r.interval} días',
    'WEEKLY' => r.interval == 1 ? 'Cada semana' : 'Cada ${r.interval} semanas',
    'MONTHLY' => r.interval == 1 ? 'Cada mes, el día ${r.dayOfMonth}' : 'Cada ${r.interval} meses, el día ${r.dayOfMonth}',
    _ => r.interval == 1 ? 'Cada año' : '${every}años',
  };
}

/// Registra las ocurrencias vencidas de las reglas automáticas (una vez por apertura y hogar).
/// Si otro dispositivo se adelantó (409) no duplica: recarga.
final autoPostProvider = FutureProvider<int>((ref) async {
  final repo = ref.watch(repositoryProvider);
  if (repo == null || !repo.household.canWrite) return 0;
  final rules = await ref.watch(recurringProvider.future);
  final today = todayIso();
  var created = 0;
  for (final r in rules.where((r) => r.active && r.autoPost)) {
    final due = dueOccurrences(r.schedule, r.nextRunOn, today);
    if (due.dates.isEmpty) continue;
    try {
      await repo.postOccurrences(r, due.dates, r.amount, due.next, !due.finished);
      created += due.dates.length;
    } on ApiException catch (e) {
      if (e.statusCode == 409) break;
      rethrow;
    }
  }
  if (created > 0) {
    ref.invalidate(transactionsProvider);
    ref.invalidate(recurringProvider);
  } else if (rules.isNotEmpty) {
    // nada que hacer
  }
  return created;
});

class RecurringScreen extends ConsumerWidget {
  const RecurringScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rules = ref.watch(recurringProvider);
    final cats = {for (final c in ref.watch(categoriesProvider).value ?? const <Category>[]) c.id: c};
    final accounts = {for (final a in ref.watch(accountsProvider).value ?? const <Account>[]) a.id: a};
    final money = ref.watch(moneyProvider);
    final canWrite = ref.watch(repositoryProvider)?.household.canWrite ?? false;
    final today = todayIso();
    final t = Theme.of(context).textTheme;
    return ScreenScaffold(
      title: 'Recurrentes',
      onRefresh: () async => ref.invalidate(recurringProvider),
      floating: canWrite ? FloatingActionButton(heroTag: 'rec-add', backgroundColor: Brand.indigo, foregroundColor: Colors.white, shape: const CircleBorder(), onPressed: () => showFormSheet(context, const RuleForm()), child: const Icon(Icons.add, size: 30)) : null,
      children: [
        rules.view(
          retry: () => ref.invalidate(recurringProvider),
          data: (list) {
            if (list.isEmpty) return const EmptyBox('Aún no tienes movimientos recurrentes.\nCrea uno con el botón + (sueldo, alquiler, suscripciones…).');
            final pending = [
              for (final r in list.where((r) => r.active && !r.autoPost))
                if (dueOccurrences(r.schedule, r.nextRunOn, today).dates.isNotEmpty) (r, dueOccurrences(r.schedule, r.nextRunOn, today)),
            ];
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (pending.isNotEmpty && canWrite) ...[
                  const SectionHeader('Por confirmar'),
                  for (final (r, due) in pending)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: SoftCard(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('${r.description} · ${due.dates.first}${due.dates.length > 1 ? ' (+${due.dates.length - 1} más)' : ''}', style: t.titleSmall),
                          const SizedBox(height: 8),
                          Row(children: [
                            FilledButton(onPressed: () => showFormSheet(context, ConfirmSheet(rule: r, date: due.dates.first)), child: const Text('Confirmar')),
                            const SizedBox(width: 8),
                            TextButton(onPressed: () => _skip(context, ref, r, due.dates.first), child: const Text('Omitir')),
                          ]),
                        ]),
                      ),
                    ),
                ],
                const SectionHeader('Reglas'),
                for (final r in list)
                  EntryRow(
                    title: r.description,
                    subtitle: '${frequencyText(r)} · próxima ${r.nextRunOn}${r.active ? '' : ' · pausada'}${r.autoPost ? ' · automática' : ''}\n${accounts[r.accountId]?.name ?? ''}',
                    amount: '${r.type == 'INCOME' ? '+' : '−'}${money(r.amount, accounts[r.accountId]?.currency ?? 'USD')}',
                    amountColor: r.type == 'INCOME' ? Brand.income : Brand.expense,
                    color: categoryColor(cats[r.categoryId], r.type == 'INCOME' ? Brand.income : Brand.expense),
                    icon: categoryIcon(cats[r.categoryId]),
                    onTap: canWrite ? () => showFormSheet(context, RuleForm(rule: r)) : null,
                  ),
              ],
            );
          },
        ),
      ],
    );
  }

  Future<void> _skip(BuildContext context, WidgetRef ref, RecurringRule r, String date) async {
    final next = nextOccurrence(r.schedule, date);
    final finished = r.endDate != null && next.compareTo(r.endDate!) > 0;
    try {
      await ref.read(repositoryProvider)!.postOccurrences(r, [date], null, next, !finished);
    } on ApiException catch (_) {}
    ref.invalidate(recurringProvider);
  }
}

class ConfirmSheet extends ConsumerStatefulWidget {
  const ConfirmSheet({super.key, required this.rule, required this.date});
  final RecurringRule rule;
  final String date;
  @override
  ConsumerState<ConfirmSheet> createState() => _ConfirmSheetState();
}

class _ConfirmSheetState extends ConsumerState<ConfirmSheet> {
  late final _amount = TextEditingController(text: widget.rule.amount);
  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
        title: 'Confirmar ${widget.rule.description}',
        saveLabel: 'Registrar',
        onSave: () async {
          final v = parseDecimalInput(_amount.text);
          if (v == null || compareDecimals(v, '0') <= 0) return 'Escribe el monto de esta vez';
          final r = widget.rule;
          final next = nextOccurrence(r.schedule, widget.date);
          final finished = r.endDate != null && next.compareTo(r.endDate!) > 0;
          try {
            await ref.read(repositoryProvider)!.postOccurrences(r, [widget.date], v, next, !finished);
          } on ApiException catch (e) {
            if (e.statusCode == 409) return 'Otro dispositivo ya la registró. Actualiza la lista.';
            rethrow;
          } finally {
            ref.invalidate(recurringProvider);
            ref.invalidate(transactionsProvider);
          }
          return null;
        },
        children: [Text('Fecha ${widget.date}'), gap(), amountField(_amount, 'Monto', autofocus: true)],
      );
}

class RuleForm extends ConsumerStatefulWidget {
  const RuleForm({super.key, this.rule});
  final RecurringRule? rule;
  @override
  ConsumerState<RuleForm> createState() => _RuleFormState();
}

class _RuleFormState extends ConsumerState<RuleForm> {
  late final _desc = TextEditingController(text: widget.rule?.description);
  late final _amount = TextEditingController(text: widget.rule?.amount);
  late final _interval = TextEditingController(text: '${widget.rule?.interval ?? 1}');
  late String _type = widget.rule?.type ?? 'EXPENSE';
  late String _freq = widget.rule?.frequency ?? 'MONTHLY';
  late String? _accountId = widget.rule?.accountId;
  late String? _categoryId = widget.rule?.categoryId;
  late DateTime _start = widget.rule == null ? DateTime.now() : DateTime.parse(widget.rule!.startDate);
  late DateTime? _end = widget.rule?.endDate == null ? null : DateTime.parse(widget.rule!.endDate!);
  late bool _auto = widget.rule?.autoPost ?? false;
  late bool _salary = widget.rule?.isSalary ?? false;
  late bool _active = widget.rule?.active ?? true;

  @override
  void dispose() {
    _desc.dispose();
    _amount.dispose();
    _interval.dispose();
    super.dispose();
  }

  Future<String?> _save() async {
    if (_desc.text.trim().isEmpty) return 'Ponle un nombre (p. ej. Alquiler)';
    final amount = parseDecimalInput(_amount.text);
    if (amount == null || compareDecimals(amount, '0') <= 0) return 'El monto debe ser mayor que cero';
    if (_accountId == null) return 'Elige la cuenta';
    final interval = int.tryParse(_interval.text.trim());
    if (interval == null || interval < 1 || interval > 365) return 'La repetición debe estar entre 1 y 365';
    if (_end != null && _end!.isBefore(_start)) return 'La fecha de fin es anterior al inicio';
    final draft = RuleDraft(
      accountId: _accountId!,
      categoryId: _categoryId,
      type: _type,
      frequency: _freq,
      interval: interval,
      dayOfMonth: _freq == 'MONTHLY' ? _start.day : null,
      startDate: todayIso(_start),
      endDate: _end == null ? null : todayIso(_end),
      autoPost: _auto,
      isSalary: _salary,
      active: _active,
      amount: amount,
      description: _desc.text.trim(),
    );
    final repo = ref.read(repositoryProvider)!;
    if (widget.rule == null) {
      await repo.createRule(draft);
    } else {
      await repo.updateRule(widget.rule!, draft, todayIso());
    }
    ref.invalidate(recurringProvider);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.rule != null;
    final accounts = (ref.watch(accountsProvider).value ?? const <Account>[]).where((a) => !a.archived).toList();
    final cats = (ref.watch(categoriesProvider).value ?? const <Category>[]).where((c) => !c.archived && c.kind == _type).toList();
    if (_categoryId != null && !cats.any((c) => c.id == _categoryId)) _categoryId = null;
    return FormSheet(
      title: editing ? 'Editar recurrente' : 'Nuevo recurrente',
      onSave: _save,
      onDelete: editing
          ? () async {
              await ref.read(repositoryProvider)!.deleteRule(widget.rule!);
              ref.invalidate(recurringProvider);
            }
          : null,
      children: [
        SegmentedButton<String>(
          segments: const [ButtonSegment(value: 'EXPENSE', label: Text('Gasto')), ButtonSegment(value: 'INCOME', label: Text('Ingreso'))],
          selected: {_type},
          onSelectionChanged: (s) => setState(() => _type = s.first),
        ),
        gap(),
        TextField(controller: _desc, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Nombre')),
        gap(),
        amountField(_amount, 'Monto'),
        gap(),
        DropdownButtonFormField<String>(
          initialValue: _accountId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Cuenta'),
          items: [for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
          onChanged: (v) => setState(() => _accountId = v),
        ),
        gap(),
        DropdownButtonFormField<String?>(
          initialValue: _categoryId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Categoría (opcional)'),
          items: [const DropdownMenuItem(value: null, child: Text('Sin categoría')), for (final c in cats) DropdownMenuItem(value: c.id, child: Text(c.name))],
          onChanged: (v) => setState(() => _categoryId = v),
        ),
        gap(),
        Row(children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: _freq,
              decoration: const InputDecoration(labelText: 'Frecuencia'),
              items: [for (final e in _freqLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => _freq = v!),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(child: TextField(controller: _interval, keyboardType: TextInputType.number, decoration: const InputDecoration(labelText: 'Cada (n)'))),
        ]),
        DateField(label: _freq == 'MONTHLY' ? 'Empieza (el día del mes se toma de aquí)' : 'Empieza', value: _start, onChanged: (d) => setState(() => _start = d ?? _start)),
        DateField(label: 'Termina (opcional)', value: _end, clearable: true, onChanged: (d) => setState(() => _end = d)),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Registrar automáticamente'), subtitle: const Text('Si no, te pide confirmar el monto cada vez'), value: _auto, onChanged: (v) => setState(() => _auto = v)),
        if (_type == 'INCOME') SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Es mi sueldo'), value: _salary, onChanged: (v) => setState(() => _salary = v)),
        if (editing) SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Activa'), value: _active, onChanged: (v) => setState(() => _active = v)),
      ],
    );
  }
}
