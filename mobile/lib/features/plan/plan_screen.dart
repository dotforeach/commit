import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models.dart';
import '../../data/period.dart';
import '../../state/data.dart';
import '../../ui/category_style.dart';
import '../../ui/widgets.dart';
import '../transactions/add_transaction_sheet.dart';

/// "Plan de finanzas": ingresos, gastos y disponible del período, con las categorías de cada lado.
class PlanScreen extends ConsumerStatefulWidget {
  const PlanScreen({super.key});
  @override
  ConsumerState<PlanScreen> createState() => _PlanScreenState();
}

class _PlanScreenState extends ConsumerState<PlanScreen> {
  PlanPeriod _period = PlanPeriod.month;
  int _offset = 0;
  bool _sortByName = false;
  bool _menuOpen = false;

  static const _labels = {PlanPeriod.week: 'Semana', PlanPeriod.month: 'Mes', PlanPeriod.quarter: 'Trimestre', PlanPeriod.year: 'Año'};

  @override
  Widget build(BuildContext context) {
    final repo = ref.watch(repositoryProvider);
    final txs = ref.watch(transactionsProvider);
    final accounts = ref.watch(accountsProvider);
    final cats = ref.watch(categoriesProvider);
    final money = ref.watch(moneyProvider);
    final range = DateRange.of(_period, offset: _offset);
    final base = repo?.baseCurrency ?? 'USD';

    final ready = txs.hasValue && accounts.hasValue && cats.hasValue;
    final err = txs.error ?? accounts.error ?? cats.error;

    Widget body;
    if (err != null) {
      body = ErrorBox(err, onRetry: () => refreshAll(ref));
    } else if (!ready) {
      body = const Padding(padding: EdgeInsets.all(48), child: Center(child: CircularProgressIndicator()));
    } else {
      final cur = {for (final a in accounts.requireValue) a.id: a.currency};
      final s = summarize(txs.requireValue, range, (id) => cur[id] ?? '', base, convert: ref.watch(converterProvider).value?.convert);
      final catById = {for (final c in cats.requireValue) c.id: c};
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(child: AmountPill(label: 'Ingresos', value: money(s.income, base), kind: PillKind.income)),
              Expanded(child: AmountPill(label: 'Gastos', value: money(s.expense, base), kind: PillKind.expense)),
              Expanded(child: AmountPill(label: 'Disponible', value: money(s.available, base), kind: PillKind.neutral)),
            ],
          ),
          if (s.borrowed != '0') Padding(padding: const EdgeInsets.only(top: 8), child: Text('Disponible incluye ${money(s.borrowed, base)} prestado, que no cuenta como ingreso.', style: Theme.of(context).textTheme.bodySmall)),
          const SizedBox(height: 28),
          _periodPicker(context),
          const SizedBox(height: 6),
          _rangeNavigator(context, range),
          const SizedBox(height: 10),
          SectionHeader('Ingresos', actions: [
            RoundIconButton(icon: Icons.sort, tooltip: 'Ordenar', onPressed: () => setState(() => _sortByName = !_sortByName)),
            RoundIconButton(icon: Icons.add, tooltip: 'Agregar ingreso', onPressed: () => showAddTransaction(context, initial: TxType.income)),
          ]),
          ..._rows(s.incomeByCategory, catById, base, money, income: true),
          const SizedBox(height: 12),
          SectionHeader('Gastos', actions: [
            RoundIconButton(icon: Icons.sort, tooltip: 'Ordenar', onPressed: () => setState(() => _sortByName = !_sortByName)),
            RoundIconButton(icon: Icons.add, tooltip: 'Agregar gasto', onPressed: () => showAddTransaction(context, initial: TxType.expense)),
          ]),
          ..._rows(s.expenseByCategory, catById, base, money, income: false),
        ],
      );
    }

    return Stack(
      children: [
        ScreenScaffold(
          title: 'Plan de finanzas',
          onRefresh: () async {
            refreshAll(ref);
            await ref.read(transactionsProvider.future);
          },
          floating: FloatingActionButton(
            heroTag: 'plan-views',
            backgroundColor: Brand.indigo,
            foregroundColor: Colors.white,
            shape: const CircleBorder(),
            onPressed: () => setState(() => _menuOpen = !_menuOpen),
            child: Icon(_menuOpen ? Icons.close : Icons.dashboard_outlined, size: 30),
          ),
          children: [body],
        ),
        if (_menuOpen) ...[
          Positioned.fill(child: GestureDetector(onTap: () => setState(() => _menuOpen = false), child: const ColoredBox(color: Colors.transparent))),
          // Acotado entre la barra de estado y el botón flotante: si no cabe, el menú se desplaza.
          Positioned(
            left: 20,
            top: MediaQuery.paddingOf(context).top + 12,
            bottom: MediaQuery.paddingOf(context).bottom + 88,
            child: Align(alignment: Alignment.bottomLeft, child: _PlanViewsMenu(onClose: () => setState(() => _menuOpen = false))),
          ),
        ],
      ],
    );
  }

  List<Widget> _rows(List<CategoryTotal> totals, Map<String, Category> catById, String base, MoneyFormatter money, {required bool income}) {
    if (totals.isEmpty) return [Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Text(income ? 'Sin ingresos en este período' : 'Sin gastos en este período'))];
    final list = [...totals];
    if (_sortByName) {
      list.sort((a, b) => (catById[a.categoryId]?.name ?? '').toLowerCase().compareTo((catById[b.categoryId]?.name ?? '').toLowerCase()));
    }
    return [
      for (final c in list)
        EntryRow(
          title: catById[c.categoryId]?.name ?? 'Sin categoría',
          amount: money(c.total, base),
          amountColor: income ? Brand.income : Brand.expense,
          color: categoryColor(catById[c.categoryId], income ? Brand.income : Brand.expense),
          icon: categoryIcon(catById[c.categoryId]),
        ),
    ];
  }

  Widget _periodPicker(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(24), border: Border.all(color: scheme.outlineVariant, width: 2)),
      clipBehavior: Clip.antiAlias,
      child: Row(
        children: [
          for (final p in PlanPeriod.values)
            Expanded(
              child: InkWell(
                onTap: () => setState(() {
                  _period = p;
                  _offset = 0;
                }),
                child: Container(
                  height: 48,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: p == _period ? surfaceTint(context) : null,
                    border: p == _period ? Border.all(color: scheme.primary, width: 2.5) : null,
                  ),
                  child: Text(_labels[p]!, style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: scheme.primary, fontWeight: p == _period ? FontWeight.w600 : null)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _rangeNavigator(BuildContext context, DateRange range) => Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          IconButton(icon: const Icon(Icons.chevron_left), onPressed: () => setState(() => _offset--)),
          GestureDetector(onTap: () => setState(() => _offset = 0), child: Text(range.label(_period), style: Theme.of(context).textTheme.titleMedium)),
          IconButton(icon: const Icon(Icons.chevron_right), onPressed: _offset >= 0 ? null : () => setState(() => _offset++)),
        ],
      );
}

/// Menú flotante "Vistas del plan".
class _PlanViewsMenu extends ConsumerWidget {
  const _PlanViewsMenu({required this.onClose});
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    Widget item(IconData icon, String label, String route) => InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () {
            onClose();
            context.push(route);
          },
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                Container(width: 54, height: 54, decoration: BoxDecoration(color: Brand.indigo, borderRadius: BorderRadius.circular(18)), child: Icon(icon, color: Colors.white)),
                const SizedBox(width: 18),
                Expanded(child: Text(label, style: t.titleMedium)),
              ],
            ),
          ),
        );
    return Material(
      elevation: 10,
      borderRadius: BorderRadius.circular(32),
      color: Theme.of(context).colorScheme.surface,
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: math.min(MediaQuery.sizeOf(context).width * .68, 360),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(22, 22, 22, 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Vistas del plan', style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              item(Icons.swap_horiz_rounded, 'Movimientos', '/movimientos'),
              item(Icons.pie_chart_outline, 'Presupuesto', '/presupuesto'),
              item(Icons.account_balance_wallet_outlined, 'Cuentas', '/cuentas'),
              const Divider(),
              item(Icons.request_quote_outlined, 'Deudas', '/deudas'),
              item(Icons.savings_outlined, 'Ahorro y metas', '/ahorro'),
              item(Icons.repeat, 'Recurrentes', '/recurrentes'),
              if (ref.watch(businessProvider).value?.enabled ?? false) item(Icons.storefront_outlined, 'Negocio', '/negocio'),
              item(Icons.school_outlined, 'Aprende', '/aprende'),
              item(Icons.calculate_outlined, 'Herramientas', '/herramientas'),
              item(Icons.receipt_long_outlined, 'Comprobantes', '/comprobantes'),
              item(Icons.currency_exchange, 'Cotizaciones', '/cotizaciones'),
              item(Icons.chat_bubble_outline, 'Mensajes', '/mensajes'),
              item(Icons.account_balance_outlined, 'Patrimonio e inversiones', '/inversiones'),
              item(Icons.trending_up, 'Mi progreso', '/progreso'),
            ],
          ),
        ),
      ),
    );
  }
}
