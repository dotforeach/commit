import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/money/decimal.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models.dart';
import '../../state/data.dart';
import '../../ui/category_style.dart';
import '../../ui/widgets.dart';
import 'budget_editor.dart';

/// Presupuesto del mes: lo gastado por categoría contra lo presupuestado (se arma y edita en la web).
class BudgetScreen extends ConsumerStatefulWidget {
  const BudgetScreen({super.key});
  @override
  ConsumerState<BudgetScreen> createState() => _BudgetScreenState();
}

class _BudgetScreenState extends ConsumerState<BudgetScreen> {
  int _offset = 0;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final month = DateTime(now.year, now.month + _offset, 1);
    final budgets = ref.watch(budgetsProvider);
    final txs = ref.watch(transactionsProvider);
    final cats = {for (final c in ref.watch(categoriesProvider).value ?? const <Category>[]) c.id: c};
    final accounts = {for (final a in ref.watch(accountsProvider).value ?? const <Account>[]) a.id: a};
    final money = ref.watch(moneyProvider);

    return ScreenScaffold(
      title: 'Presupuesto',
      onRefresh: () async {
        refreshAll(ref);
        await ref.read(budgetsProvider.future);
      },
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => _offset--)),
            Text(_cap(DateFormat('MMMM y', 'es').format(month)), style: Theme.of(context).textTheme.titleLarge),
            IconButton(icon: const Icon(Icons.chevron_right), onPressed: () => setState(() => _offset++)),
          ],
        ),
        const SizedBox(height: 12),
        budgets.view(
          retry: () => ref.invalidate(budgetsProvider),
          data: (all) {
            final b = all.where((x) => x.year == month.year && x.month == month.month).firstOrNull;
            final canWrite = ref.watch(repositoryProvider)?.household.canWrite ?? false;
            if (b == null) {
              final previous = all.where((x) => x.year * 12 + x.month < month.year * 12 + month.month).toList()..sort((a, b) => (b.year * 12 + b.month).compareTo(a.year * 12 + a.month));
              return Column(children: [
                const EmptyBox('No hay presupuesto para este mes.'),
                if (canWrite) ...[
                  const SizedBox(height: 16),
                  FilledButton(onPressed: () => showBudgetEditor(context, year: month.year, month: month.month), child: const Text('Crear presupuesto')),
                  if (previous.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    OutlinedButton(onPressed: () => showBudgetEditor(context, year: month.year, month: month.month, copyFrom: previous.first), child: const Text('Copiar el del mes anterior')),
                  ],
                ],
              ]);
            }
            if (!txs.hasValue) return const Center(child: CircularProgressIndicator());
            final key = '${month.year}-${month.month.toString().padLeft(2, '0')}';
            final spentBy = <String?, List<String>>{};
            for (final t in txs.requireValue) {
              if (t.type != TxType.expense || !t.date.startsWith(key)) continue;
              if (accounts[t.accountId]?.currency != b.currency) continue;
              (spentBy[t.categoryId] ??= []).add(t.amount);
            }
            String spentOf(String? id) => addDecimals(spentBy[id] ?? const ['0']);
            final totalBudget = addDecimals([for (final i in b.items) i.amount]);
            final totalSpent = addDecimals([for (final i in b.items) spentOf(i.categoryId)]);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(child: AmountPill(label: 'Presupuestado', value: money(totalBudget, b.currency), kind: PillKind.neutral)),
                    Expanded(child: AmountPill(label: 'Gastado', value: money(totalSpent, b.currency), kind: PillKind.expense)),
                    Expanded(child: AmountPill(label: 'Restante', value: money(subDecimals(totalBudget, totalSpent), b.currency), kind: PillKind.income)),
                  ],
                ),
                const SizedBox(height: 24),
                if (canWrite) Align(alignment: Alignment.centerRight, child: TextButton.icon(onPressed: () => showBudgetEditor(context, year: month.year, month: month.month, budget: b), icon: const Icon(Icons.edit_outlined), label: const Text('Editar'))),
                for (final i in b.items) _BudgetLine(item: i, category: cats[i.categoryId], spent: spentOf(i.categoryId), currency: b.currency, money: money),
              ],
            );
          },
        ),
      ],
    );
  }

  String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);
}

class _BudgetLine extends StatelessWidget {
  const _BudgetLine({required this.item, required this.category, required this.spent, required this.currency, required this.money});
  final BudgetItem item;
  final Category? category;
  final String spent;
  final String currency;
  final MoneyFormatter money;

  @override
  Widget build(BuildContext context) {
    final ratio = ratioOf(spent, item.amount);
    final over = compareDecimals(spent, item.amount) > 0;
    final warn = !over && ratio * 100 >= item.alertThreshold;
    final color = over ? Brand.expense : (warn ? Colors.orange.shade700 : Brand.income);
    return Padding(
      padding: const EdgeInsets.only(bottom: 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(categoryIcon(category), size: 26),
            const SizedBox(width: 12),
            Expanded(child: Text(category?.name ?? 'Categoría', style: Theme.of(context).textTheme.titleMedium)),
            Text('${money(spent, currency)} / ${money(item.amount, currency)}', style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: over ? Brand.expense : null)),
          ]),
          const SizedBox(height: 8),
          ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: ratio.clamp(0, 1).toDouble(), minHeight: 10, color: color, backgroundColor: surfaceTint(context))),
        ],
      ),
    );
  }
}
