import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/card_cycle.dart';
import '../../core/money/decimal.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models.dart';
import '../../data/period.dart';
import '../../state/data.dart';
import '../../ui/form_sheet.dart';
import '../../ui/widgets.dart';
import '../accounts/account_sheet.dart';

/// Resumen estimado del mes de cierre dado. Las compras en cuotas suman por la cuota de cada mes,
/// no por su total.
StatementEstimate estimateStatement(Account card, String month, List<Transaction> txs, List<InstallmentPlan> plans) {
  final info = card.card!;
  final cycle = cycleFor(month, info.closingDay, info.dueDay);
  final next = cycleFor(shiftMonth(month, 1), info.closingDay, info.dueDay);
  final own = txs.where((t) => t.accountId == card.id).toList();
  final charges = addDecimals([for (final t in own) if (t.type == TxType.expense && t.installmentPlanId == null && t.date.compareTo(cycle.start) >= 0 && t.date.compareTo(cycle.closing) <= 0) t.amount]);
  final installments = addDecimals([
    for (final p in plans.where((p) => p.creditCardId == card.id))
      for (final i in p.installments)
        if (i.dueMonth.substring(0, 7) == month) i.amount,
  ]);
  final total = addDecimals([charges, installments]);
  // Pagos imputados a este resumen: los que entran después de su cierre y hasta el cierre siguiente.
  final paid = addDecimals([for (final t in own) if ((t.type == TxType.transferIn || t.type == TxType.income) && t.date.compareTo(cycle.closing) > 0 && t.date.compareTo(next.closing) <= 0) t.amount]);
  final rest = subDecimals(total, paid);
  return StatementEstimate(cycle, charges, installments, total, paid, compareDecimals(rest, '0') > 0 ? rest : '0');
}

class CardScreen extends ConsumerStatefulWidget {
  const CardScreen({super.key, required this.accountId});
  final String accountId;
  @override
  ConsumerState<CardScreen> createState() => _CardScreenState();
}

class _CardScreenState extends ConsumerState<CardScreen> {
  String? _month;

  @override
  Widget build(BuildContext context) {
    final accounts = ref.watch(accountsProvider);
    final txs = ref.watch(transactionsProvider);
    final plans = ref.watch(installmentPlansProvider);
    final money = ref.watch(moneyProvider);
    final canWrite = ref.watch(repositoryProvider)?.household.canWrite ?? false;
    final t = Theme.of(context).textTheme;
    final card = accounts.value?.where((a) => a.id == widget.accountId).firstOrNull;
    return ScreenScaffold(
      title: card?.name ?? 'Tarjeta',
      onRefresh: () async => refreshAll(ref),
      floating: canWrite && card?.card != null
          ? FloatingActionButton.extended(heroTag: 'card-inst', backgroundColor: Brand.indigo, foregroundColor: Colors.white, onPressed: () => showFormSheet(context, InstallmentSheet(card: card!)), icon: const Icon(Icons.add), label: const Text('Compra en cuotas'))
          : null,
      children: [
        if (card == null || card.card == null || !txs.hasValue || !plans.hasValue)
          const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
        else
          Builder(builder: (_) {
            final info = card.card!;
            final today = todayIso();
            final month = _month ?? statementMonthOf(today, info.closingDay);
            final est = estimateStatement(card, month, txs.requireValue, plans.value!);
            final cur = card.currency;
            final upcoming = [
              for (var i = 1; i <= 3; i++)
                (shiftMonth(month, i), addDecimals([for (final p in plans.value!.where((p) => p.creditCardId == card.id)) for (final x in p.installments) if (x.dueMonth.substring(0, 7) == shiftMonth(month, i)) x.amount])),
            ];
            final myPlans = plans.value!.where((p) => p.creditCardId == card.id && p.installments.any((i) => i.dueMonth.substring(0, 7).compareTo(month) > 0)).toList();
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                IconButton(onPressed: () => setState(() => _month = shiftMonth(month, -1)), icon: const Icon(Icons.chevron_left)),
                Text('Resumen de $month', style: t.titleMedium),
                IconButton(onPressed: () => setState(() => _month = shiftMonth(month, 1)), icon: const Icon(Icons.chevron_right)),
              ]),
              SoftCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Por pagar', style: t.bodyMedium),
                  Text(money(est.due, cur), style: t.headlineMedium?.copyWith(fontWeight: FontWeight.w700, color: Brand.expense)),
                  const SizedBox(height: 8),
                  Text('Ciclo ${est.cycle.start} → ${est.cycle.closing} · vence ${est.cycle.due}', style: t.bodySmall),
                  const Divider(height: 24),
                  _line('Consumos del ciclo', money(est.charges, cur)),
                  _line('Cuotas de este mes', money(est.installments, cur)),
                  _line('Total del resumen', money(est.total, cur)),
                  _line('Pagos hechos', money(est.paid, cur)),
                  if (info.creditLimit != null) _line('Límite', money(info.creditLimit!, cur)),
                ]),
              ),
              const SectionHeader('Cuotas comprometidas'),
              for (final (m, a) in upcoming) _line(m, compareDecimals(a, '0') == 0 ? '—' : money(a, cur)),
              if (myPlans.isNotEmpty) ...[
                const SectionHeader('Compras en cuotas'),
                for (final p in myPlans)
                  Builder(builder: (_) {
                    final left = p.installments.where((i) => i.dueMonth.substring(0, 7).compareTo(month) > 0).length;
                    final tx = txs.requireValue.where((x) => x.id == p.transactionId).firstOrNull;
                    return EntryRow(title: tx?.description ?? 'Compra en cuotas', subtitle: '${p.installmentsCount} cuotas de ${money(p.installmentAmount, cur)} · faltan $left', amount: money(p.totalAmount, cur), amountColor: Brand.expense, color: Brand.indigo, icon: Icons.credit_card);
                  }),
              ],
              if (canWrite) Padding(padding: const EdgeInsets.only(top: 16), child: OutlinedButton.icon(onPressed: () => showAccountSheet(context, account: card), icon: const Icon(Icons.edit_outlined), label: const Text('Editar tarjeta'))),
            ]);
          }),
      ],
    );
  }

  Widget _line(String a, String b) => Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [Text(a), Text(b, style: const TextStyle(fontWeight: FontWeight.w600))]));
}

class InstallmentSheet extends ConsumerStatefulWidget {
  const InstallmentSheet({super.key, required this.card});
  final Account card;
  @override
  ConsumerState<InstallmentSheet> createState() => _InstallmentSheetState();
}

class _InstallmentSheetState extends ConsumerState<InstallmentSheet> {
  final _desc = TextEditingController();
  final _total = TextEditingController();
  final _count = TextEditingController(text: '6');
  String? _categoryId;
  DateTime _date = DateTime.now();

  @override
  void dispose() {
    _desc.dispose();
    _total.dispose();
    _count.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cats = (ref.watch(categoriesProvider).value ?? const <Category>[]).where((c) => !c.archived && c.kind == 'EXPENSE').toList();
    final total = parseDecimalInput(_total.text);
    final n = int.tryParse(_count.text);
    final preview = total != null && n != null && n >= 2 && n <= 72 ? splitInstallments(total, n) : null;
    final money = ref.watch(moneyProvider);
    return FormSheet(
      title: 'Compra en cuotas',
      onSave: () async {
        if (_desc.text.trim().isEmpty) return 'Describe la compra';
        if (total == null || compareDecimals(total, '0') <= 0) return 'Escribe el total de la compra';
        if (n == null || n < 2 || n > 72) return 'Las cuotas deben ser entre 2 y 72';
        await ref.read(repositoryProvider)!.createInstallmentPlan(widget.card, date: todayIso(_date), total: total, count: n, categoryId: _categoryId, description: _desc.text.trim());
        ref.invalidate(installmentPlansProvider);
        ref.invalidate(transactionsProvider);
        return null;
      },
      children: [
        TextField(controller: _desc, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Compra')),
        gap(),
        Row(children: [
          Expanded(flex: 2, child: TextField(controller: _total, keyboardType: const TextInputType.numberWithOptions(decimal: true), onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: 'Total', prefixText: '${widget.card.currency} '))),
          const SizedBox(width: 12),
          Expanded(child: TextField(controller: _count, keyboardType: TextInputType.number, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Cuotas'))),
        ]),
        if (preview != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text('${preview.length} cuotas de ${money(preview.first, widget.card.currency)}${preview.last != preview.first ? ' (la última ${money(preview.last, widget.card.currency)})' : ''}, sin interés')),
        gap(),
        DropdownButtonFormField<String?>(
          initialValue: _categoryId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Categoría (opcional)'),
          items: [const DropdownMenuItem(value: null, child: Text('Sin categoría')), for (final c in cats) DropdownMenuItem(value: c.id, child: Text(c.name))],
          onChanged: (v) => setState(() => _categoryId = v),
        ),
        DateField(label: 'Fecha de la compra', value: _date, onChanged: (d) => setState(() => _date = d ?? _date)),
      ],
    );
  }
}
