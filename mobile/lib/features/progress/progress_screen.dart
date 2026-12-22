import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money/converter.dart';
import '../../core/money/decimal.dart';
import '../../core/theme/app_theme.dart';
import '../../data/investments.dart';
import '../../data/models.dart';
import '../../data/period.dart';
import '../../state/data.dart';
import '../../ui/widgets.dart';
import '../investments/investments_screen.dart' show priceResolver;
import 'progress_engine.dart';

const _liquid = {AccountType.cash, AccountType.checking, AccountType.savings, AccountType.digitalWallet};

/// Resumen de las finanzas del hogar en su moneda principal (convierte con las cotizaciones).
final snapshotProvider = Provider<AsyncValue<FinanceSnapshot>>((ref) {
  final accounts = ref.watch(accountsProvider);
  final txs = ref.watch(transactionsProvider);
  final budgets = ref.watch(budgetsProvider);
  final debts = ref.watch(debtsProvider);
  final goals = ref.watch(goalsProvider);
  final deposits = ref.watch(depositsProvider);
  final inv = ref.watch(investmentsProvider);
  final base = ref.watch(repositoryProvider)?.baseCurrency;
  final conv = ref.watch(converterProvider).value ?? Converter(const []);
  for (final a in [accounts, txs, budgets, debts, goals, deposits, inv]) {
    if (a.hasError) return AsyncValue.error(a.error!, a.stackTrace ?? StackTrace.current);
    if (!a.hasValue) return const AsyncValue.loading();
  }
  if (base == null) return const AsyncValue.loading();
  final accs = accounts.requireValue;
  final list = txs.requireValue;
  String currencyOf(String id) => accs.where((a) => a.id == id).firstOrNull?.currency ?? base;
  double d(String v) => double.tryParse(v) ?? 0;
  // Convierte a la moneda base (0 si no hay cotización).
  double toBase(String amount, String from) => from == base ? d(amount) : d(conv.convert(amount, from, base) ?? '0');
  final today = todayIso();
  final months = lastFullMonths(today);
  double monthly(TxType type) {
    final withData = months.where((m) => list.any((t) => t.date.startsWith(m))).length;
    if (withData == 0) return 0;
    final total = list.where((t) => t.type == type && months.any(t.date.startsWith)).fold<double>(0, (s, t) => s + toBase(t.amount, currencyOf(t.accountId)));
    return total / withData;
  }

  final emergency = goals.requireValue.where((g) => g.kind == 'EMERGENCY_FUND' && (g.status == 'ACTIVE' || g.status == 'ACHIEVED')).toList();
  final activeDebts = debts.requireValue.where((x) => x.status == 'ACTIVE').toList();
  final now = DateTime.now();
  final budget = budgets.requireValue.where((b) => b.year == now.year && b.month == now.month).firstOrNull;
  int? items;
  var over = 0;
  if (budget != null && budget.items.isNotEmpty) {
    items = budget.items.length;
    final key = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    for (final i in budget.items) {
      final spent = list.where((t) => t.type == TxType.expense && t.categoryId == i.categoryId && t.date.startsWith(key) && currencyOf(t.accountId) == budget.currency).map((t) => t.amount);
      if (compareDecimals(addDecimals(spent), i.amount) > 0) over++;
    }
  }
  final balances = computeBalances(accs, list);
  final priceOf = priceResolver(inv.requireValue, conv);
  final holdings = computeHoldings(inv.requireValue.trades, priceOf).where((h) => h.quantity > 0).toList();
  final assetsById = {for (final a in inv.requireValue.assets) a.id: a};
  final activeDeposits = deposits.requireValue.where((d) => d.status == 'ACTIVE').toList();
  final classes = {for (final h in holdings) assetsById[h.assetId]?.assetClass, if (activeDeposits.isNotEmpty) 'DEPOSIT'};
  final invested = holdings.fold<double>(0, (s, h) => s + toBase((h.marketValue ?? h.costBasis).toString(), assetsById[h.assetId]?.currency ?? base)) + activeDeposits.fold<double>(0, (s, d) => s + toBase(d.principal, d.currency));
  final active = accs.where((a) => !a.archived).toList();
  return AsyncValue.data(FinanceSnapshot(
    avgIncome: monthly(TxType.income),
    avgExpenses: monthly(TxType.expense),
    emergencySaved: emergency.fold<double>(0, (s, g) => s + toBase(g.saved, g.currency)),
    hasEmergencyGoal: emergency.isNotEmpty,
    monthlyDebtPayments: activeDebts.fold<double>(0, (s, x) {
      final min = x.minimumPayment != null ? d(x.minimumPayment!) : (x.termMonths != null ? frenchPayment(d(x.originalAmount), d(x.annualRate ?? '0'), x.termMonths!) : 0.0);
      return s + toBase(min.toString(), x.currency);
    }),
    highRateDebts: activeDebts.where((x) => x.kind == 'CREDIT_CARD_BALANCE' || d(x.annualRate ?? '0') >= 0.3).length,
    budgetItems: items,
    budgetOver: over,
    monthsRecorded: months.where((m) => list.any((t) => t.date.startsWith(m))).length,
    accounts: active.length,
    transactions: list.length,
    hasIncomeSource: list.any((t) => t.type == TxType.income),
    investedValue: invested,
    investmentClasses: classes.length,
    liquidCash: active.where((a) => _liquid.contains(a.type)).fold<double>(0, (s, a) {
      final v = toBase(balances[a.id] ?? '0', a.currency);
      return s + (v > 0 ? v : 0);
    }),
  ));
});

String _scoreLabel(int s) => s >= 80 ? '¡Excelente!' : s >= 60 ? 'Bien' : s >= 30 ? 'Vas encaminado' : 'Recién empiezas';

String _componentText(ScoreComponent c) {
  final v = c.value;
  String pct(double x) => '${(x * 100).round()}%';
  return switch (c.key) {
    'savings' => v == null ? 'Sin ingresos registrados en los últimos meses.' : 'Ahorras el ${pct(v)} de tus ingresos (ideal: 20% o más).',
    'emergency' => 'Cubre ${v?.toStringAsFixed(1) ?? 0} meses de gastos (ideal: 6).',
    'debt' => 'Tus cuotas son el ${pct(v ?? 0)} de tus ingresos (ideal: 10% o menos).',
    'budget' => v == null ? 'No tienes presupuesto este mes.' : 'El ${pct(v)} de tus categorías está dentro del límite.',
    _ => 'Registraste movimientos ${v?.round() ?? 0} de los últimos 3 meses.',
  };
}

const _componentNames = {'savings': 'Tasa de ahorro', 'emergency': 'Fondo de emergencia', 'debt': 'Peso de las deudas', 'budget': 'Presupuesto', 'consistency': 'Constancia'};

class ProgressScreen extends ConsumerWidget {
  const ProgressScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final snap = ref.watch(snapshotProvider);
    final t = Theme.of(context).textTheme;
    return ScreenScaffold(
      title: 'Mi progreso',
      onRefresh: () async => refreshAll(ref),
      children: [
        snap.view(
          retry: () => refreshAll(ref),
          data: (s) {
            final score = healthScore(s);
            final path = levels(s);
            final tipList = tips(s);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SoftCard(
                  child: Column(children: [
                    Text('De 0 a 100', style: t.bodyMedium),
                    Text('${score.score}', style: t.displayLarge?.copyWith(fontWeight: FontWeight.w700, color: Brand.indigo)),
                    Text(_scoreLabel(score.score), style: t.titleMedium),
                  ]),
                ),
                const SectionHeader('Cómo se calcula'),
                for (final c in score.components)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(children: [Expanded(child: Text(_componentNames[c.key]!, style: t.titleSmall)), Text('${c.points.toStringAsFixed(c.points % 1 == 0 ? 0 : 1)} / ${c.max.round()}')]),
                      const SizedBox(height: 4),
                      ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: c.max == 0 ? 0 : c.points / c.max, minHeight: 8, color: Brand.income)),
                      const SizedBox(height: 4),
                      Text(_componentText(c), style: t.bodySmall),
                    ]),
                  ),
                if (tipList.isNotEmpty) ...[
                  const SectionHeader('Qué hacer ahora'),
                  for (final tip in tipList.take(4))
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: SoftCard(
                        onTap: () => context.push(tip.route),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(tip.title, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                          const SizedBox(height: 4),
                          Text(tip.body, style: t.bodyMedium),
                        ]),
                      ),
                    ),
                ],
                const SectionHeader('Tu ruta'),
                if (path.current >= path.levels.length) const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('¡Completaste los 7 niveles! Mantén el rumbo.')),
                for (var i = 0; i < path.levels.length; i++) _LevelTile(index: i, level: path.levels[i], current: i == path.current),
                const SizedBox(height: 8),
                Text('Los montos en otras monedas se convierten con las cotizaciones disponibles.', style: t.bodySmall),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _LevelTile extends StatelessWidget {
  const _LevelTile({required this.index, required this.level, required this.current});
  final int index;
  final Level level;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SoftCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Icon(level.done ? Icons.check_circle : (current ? Icons.radio_button_checked : Icons.radio_button_unchecked), color: level.done ? Brand.income : (current ? Brand.indigo : Colors.grey)),
            const SizedBox(width: 10),
            Expanded(child: Text('Nivel ${index + 1} · ${level.name}', style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600))),
          ]),
          if (current || level.done) ...[
            const SizedBox(height: 6),
            Text(level.goal, style: t.bodyMedium),
            if (current)
              for (final c in level.checks) Padding(padding: const EdgeInsets.only(top: 4), child: Row(children: [Icon(c.done ? Icons.check : Icons.close, size: 16, color: c.done ? Brand.income : Colors.grey), const SizedBox(width: 6), Expanded(child: Text(c.label))])),
          ],
        ]),
      ),
    );
  }
}
