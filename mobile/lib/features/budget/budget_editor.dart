import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money/decimal.dart';
import '../../data/models.dart';
import '../../state/data.dart';
import '../../ui/form_sheet.dart';

Future<void> showBudgetEditor(BuildContext context, {required int year, required int month, Budget? budget, Budget? copyFrom}) =>
    showFormSheet(context, BudgetEditor(year: year, month: month, budget: budget, copyFrom: copyFrom));

/// Crea o edita el presupuesto del mes: un monto por categoría de gasto (los vacíos no cuentan).
class BudgetEditor extends ConsumerStatefulWidget {
  const BudgetEditor({super.key, required this.year, required this.month, this.budget, this.copyFrom});
  final int year;
  final int month;
  final Budget? budget;
  final Budget? copyFrom;
  @override
  ConsumerState<BudgetEditor> createState() => _BudgetEditorState();
}

class _BudgetEditorState extends ConsumerState<BudgetEditor> {
  final _controllers = <String, TextEditingController>{};
  late final _income = TextEditingController(text: (widget.budget ?? widget.copyFrom)?.expectedIncome);

  TextEditingController _c(String categoryId) {
    return _controllers.putIfAbsent(categoryId, () {
      final src = widget.budget ?? widget.copyFrom;
      return TextEditingController(text: src?.items.where((i) => i.categoryId == categoryId).firstOrNull?.amount);
    });
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    _income.dispose();
    super.dispose();
  }

  Future<String?> _save() async {
    final repo = ref.read(repositoryProvider)!;
    final src = widget.budget ?? widget.copyFrom;
    final items = <BudgetDraftItem>[];
    for (final e in _controllers.entries) {
      if (e.value.text.trim().isEmpty) continue;
      final amount = parseDecimalInput(e.value.text);
      if (amount == null || isNegative(amount)) return 'Hay un monto inválido';
      if (compareDecimals(amount, '0') == 0) continue;
      final old = src?.items.where((i) => i.categoryId == e.key).firstOrNull;
      items.add(BudgetDraftItem(categoryId: e.key, amount: amount, rollover: old?.rollover ?? false, alertThreshold: old?.alertThreshold ?? 80));
    }
    // Categorías del presupuesto de origen que no se mostraron (archivadas) se conservan.
    for (final old in src?.items ?? const <BudgetItem>[]) {
      if (!_controllers.containsKey(old.categoryId)) items.add(BudgetDraftItem(categoryId: old.categoryId, amount: old.amount, rollover: old.rollover, alertThreshold: old.alertThreshold));
    }
    if (items.isEmpty) return 'Pon al menos un monto';
    String? income;
    if (_income.text.trim().isNotEmpty) {
      income = parseDecimalInput(_income.text);
      if (income == null) return 'El ingreso esperado no es un monto válido';
    }
    final draft = BudgetDraft(method: src?.method ?? 'CATEGORY', currency: src?.currency ?? repo.baseCurrency, expectedIncome: income, items: items);
    if (widget.budget == null) {
      await repo.createBudget(widget.year, widget.month, draft);
    } else {
      await repo.updateBudget(widget.budget!, draft);
    }
    ref.invalidate(budgetsProvider);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final cats = (ref.watch(categoriesProvider).value ?? const <Category>[]).where((c) => !c.archived && c.kind == 'EXPENSE').toList()..sort((a, b) => a.name.compareTo(b.name));
    final currency = (widget.budget ?? widget.copyFrom)?.currency ?? ref.watch(repositoryProvider)?.baseCurrency ?? 'USD';
    return FormSheet(
      title: widget.budget == null ? 'Crear presupuesto' : 'Editar presupuesto',
      onSave: _save,
      onDelete: widget.budget == null
          ? null
          : () async {
              await ref.read(repositoryProvider)!.deleteBudget(widget.budget!);
              ref.invalidate(budgetsProvider);
            },
      deleteLabel: 'Eliminar presupuesto',
      children: [
        amountField(_income, 'Ingreso esperado (opcional)', prefix: currency),
        gap(16),
        Text('Monto por categoría', style: Theme.of(context).textTheme.titleMedium),
        gap(8),
        for (final c in cats) Padding(padding: const EdgeInsets.only(bottom: 10), child: amountField(_c(c.id), c.name, prefix: currency)),
      ],
    );
  }
}
