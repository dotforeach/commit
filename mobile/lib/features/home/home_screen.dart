import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models.dart';
import '../../data/period.dart';
import '../../state/data.dart';
import '../../state/session.dart';
import '../../ui/category_style.dart';
import '../../ui/version_footer.dart';
import '../../ui/widgets.dart';
import '../accounts/account_sheet.dart';
import '../notifications/notifications_screen.dart';
import '../transactions/add_transaction_sheet.dart';
import '../recurring/recurring_screen.dart';

/// Resumen del mes del hogar activo en la moneda base.
final monthSummaryProvider = Provider<AsyncValue<PeriodSummary>>((ref) {
  final repo = ref.watch(repositoryProvider);
  final txs = ref.watch(transactionsProvider);
  final accounts = ref.watch(accountsProvider);
  final conv = ref.watch(converterProvider).value;
  if (repo == null) return const AsyncLoading();
  if (txs.hasError) return AsyncError(txs.error!, txs.stackTrace ?? StackTrace.empty);
  if (accounts.hasError) return AsyncError(accounts.error!, accounts.stackTrace ?? StackTrace.empty);
  if (!txs.hasValue || !accounts.hasValue) return const AsyncLoading();
  final cur = {for (final a in accounts.requireValue) a.id: a.currency};
  return AsyncData(summarize(txs.requireValue, DateRange.of(PlanPeriod.month), (id) => cur[id] ?? '', repo.baseCurrency, convert: conv?.convert));
});

/// Primeros pasos para una cuenta nueva: crear una cuenta, anotar un movimiento y armar el presupuesto.
class _GettingStarted extends ConsumerWidget {
  const _GettingStarted();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(accountsProvider).value;
    final txs = ref.watch(transactionsProvider).value;
    final budgets = ref.watch(budgetsProvider).value;
    if (accounts == null || txs == null || budgets == null) return const SizedBox.shrink();
    final steps = [
      (done: accounts.isNotEmpty, icon: Icons.account_balance_wallet_outlined, title: 'Crea tu primera cuenta', sub: 'Efectivo, banco o tarjeta, con su saldo actual.', go: () => showAccountSheet(context)),
      (done: txs.isNotEmpty, icon: Icons.swap_horiz_rounded, title: 'Anota un movimiento', sub: 'Un gasto o un ingreso de hoy.', go: () => showAddTransaction(context)),
      (done: budgets.isNotEmpty, icon: Icons.pie_chart_outline, title: 'Arma tu presupuesto', sub: 'Cuánto quieres gastar este mes.', go: () => context.push('/presupuesto')),
    ];
    if (steps.every((s) => s.done)) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: SoftCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Primeros pasos', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final s in steps)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(s.done ? Icons.check_circle : s.icon, color: s.done ? Brand.income : null),
              title: Text(s.title, style: TextStyle(decoration: s.done ? TextDecoration.lineThrough : null)),
              subtitle: Text(s.sub),
              onTap: s.done ? null : s.go,
            ),
        ]),
      ),
    );
  }
}

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(autoPostProvider); // registra los recurrentes automáticos vencidos
    final t = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: () async {
            refreshAll(ref);
            await ref.read(transactionsProvider.future);
          },
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
            children: [
              Row(
                children: [
                  Expanded(child: Text('Commit', style: t.displaySmall?.copyWith(fontWeight: FontWeight.w700))),
                  Badge(
                    isLabelVisible: ref.watch(unreadCountProvider) > 0,
                    label: Text('${ref.watch(unreadCountProvider)}'),
                    child: RoundIconButton(icon: Icons.notifications_none, tooltip: 'Notificaciones', onPressed: () => context.push('/notificaciones')),
                  ),
                  const SizedBox(width: 8),
                  RoundIconButton(icon: Icons.more_horiz, tooltip: 'Más', onPressed: () => _showMenu(context, ref)),
                ],
              ),
              const SizedBox(height: 24),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(child: QuickAction(icon: Icons.checklist_rounded, label: 'Plan', onTap: () => context.push('/plan'))),
                  Expanded(child: QuickAction(icon: Icons.swap_horiz_rounded, label: 'Movimientos', onTap: () => context.push('/movimientos'))),
                  Expanded(child: QuickAction(icon: Icons.account_balance_wallet_outlined, label: 'Cuentas', onTap: () => context.push('/cuentas'))),
                  Expanded(child: QuickAction(icon: Icons.trending_up, label: 'Progreso', onTap: () => context.push('/progreso'))),
                  Expanded(child: QuickAction(icon: Icons.account_circle_outlined, label: 'Perfil', onTap: () => context.push('/perfil'))),
                ],
              ),
              const SizedBox(height: 28),
              const _GettingStarted(),
              const _MonthCard(),
              const SizedBox(height: 16),
              const _UpcomingCard(),
              const SizedBox(height: 16),
              const _RecentCard(),
              const VersionFooter(),
            ],
          ),
        ),
      ),
    );
  }

  void _showMenu(BuildContext context, WidgetRef ref) {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheet) {
        Widget item(IconData icon, String label, VoidCallback onTap) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SoftCard(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 16),
                onTap: () {
                  Navigator.pop(sheet);
                  onTap();
                },
                child: Row(children: [Icon(icon, size: 28), const SizedBox(width: 18), Expanded(child: Text(label, style: Theme.of(sheet).textTheme.titleMedium)), const Icon(Icons.chevron_right)]),
              ),
            );
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                item(Icons.auto_awesome_outlined, 'Asistente IA', () => context.push('/asistente')),
                item(Icons.dashboard_customize_outlined, 'Presupuesto', () => context.push('/presupuesto')),
                item(Icons.settings_outlined, 'Ajustes', () => context.push('/ajustes')),
                item(Icons.savings_outlined, 'Ahorro y metas', () => context.push('/ahorro')),
                item(Icons.help_outline, 'Ayuda', () => _help(context)),
                item(Icons.info_outline, 'Acerca de', () => _about(context)),
                Row(
                  children: [
                    Expanded(
                      child: SoftCard(
                        padding: const EdgeInsets.symmetric(vertical: 18),
                        onTap: () {
                          Navigator.pop(sheet);
                          ref.read(sessionProvider.notifier).lock();
                        },
                        child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.lock_outline), SizedBox(width: 10), Text('Bloquear')]),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: SoftCard(
                        padding: const EdgeInsets.symmetric(vertical: 18),
                        onTap: () async {
                          Navigator.pop(sheet);
                          await Clipboard.setData(const ClipboardData(text: 'Te recomiendo Commit: finanzas personales para Panamá con tus datos cifrados en tu dispositivo.'));
                          if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Mensaje copiado: pégalo donde quieras compartirlo')));
                        },
                        child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [Icon(Icons.share_outlined), SizedBox(width: 10), Text('Recomendar')]),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _help(BuildContext context) => showDialog<void>(
        context: context,
        builder: (_) => AlertDialog(
          title: const Text('Ayuda'),
          content: const Text(
            'Tus datos financieros se cifran en tu dispositivo: la clave de descifrado nunca sale de aquí.\n\n'
            '• Si la olvidas, usa tu frase de recuperación de 24 palabras en la web de Commit.\n'
            '• Para crear tu cuenta, hogares compartidos o importar y exportar datos, usa la web.\n'
            '• Mantén presionado un movimiento para eliminarlo.',
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Entendido'))],
        ),
      );

  void _about(BuildContext context) => showAboutDialog(
        context: context,
        applicationName: 'Commit',
        applicationVersion: '1.0.0',
        applicationLegalese: 'Finanzas personales de 0 a 100, pensadas para Panamá.\nCifrado de conocimiento cero con X-Wing (X25519 + ML-KEM-768).',
      );
}

class _MonthCard extends ConsumerWidget {
  const _MonthCard();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(monthSummaryProvider);
    final money = ref.watch(moneyProvider);
    final base = ref.watch(repositoryProvider)?.baseCurrency ?? 'USD';
    return SoftCard(
      onTap: () => context.push('/plan'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      child: s.when(
        loading: () => const SizedBox(height: 90, child: Center(child: CircularProgressIndicator())),
        error: (e, _) => ErrorBox(e, onRetry: () => refreshAll(ref)),
        data: (v) => Column(
          children: [
            Row(
              children: [
                Expanded(child: AmountPill(label: 'Ingresos', value: money(v.income, base), kind: PillKind.income, compact: true)),
                const SizedBox(width: 6),
                Expanded(child: AmountPill(label: 'Gastos', value: money(v.expense, base), kind: PillKind.expense, compact: true)),
                const SizedBox(width: 6),
                Expanded(child: AmountPill(label: 'Disponible', value: money(v.available, base), kind: PillKind.neutral, compact: true)),
                const Icon(Icons.chevron_right),
              ],
            ),
            if (v.borrowed != '0') Padding(padding: const EdgeInsets.only(top: 8), child: Text('Disponible incluye ${money(v.borrowed, base)} prestado', style: Theme.of(context).textTheme.bodySmall)),
          ],
        ),
      ),
    );
  }
}

/// Próximos pagos de deudas activas con día de pago.
class _UpcomingCard extends ConsumerWidget {
  const _UpcomingCard();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final debts = ref.watch(debtsProvider);
    final money = ref.watch(moneyProvider);
    final t = Theme.of(context).textTheme;
    final today = DateTime.now().day;
    final upcoming = (debts.value ?? const <Debt>[]).where((d) => d.isActive && d.paymentDay != null && d.minimumPayment != null).toList()
      ..sort((a, b) => ((a.paymentDay! - today) % 31).compareTo((b.paymentDay! - today) % 31));
    return SoftCard(
      onTap: () => context.push('/deudas'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Próximos pagos', style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 14),
          if (upcoming.isEmpty)
            const EmptyBox('No hay pagos próximos')
          else
            for (final d in upcoming.take(3))
              EntryRow(title: d.name, subtitle: 'Día ${d.paymentDay}', amount: money(d.minimumPayment!, d.currency), color: Brand.expense, icon: Icons.event_outlined),
        ],
      ),
    );
  }
}

class _RecentCard extends ConsumerWidget {
  const _RecentCard();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final txs = ref.watch(transactionsProvider);
    final cats = ref.watch(categoriesProvider).value ?? const <Category>[];
    final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
    final money = ref.watch(moneyProvider);
    final catById = {for (final c in cats) c.id: c};
    final accById = {for (final a in accounts) a.id: a};
    return SoftCard(
      onTap: () => context.push('/movimientos'),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [Expanded(child: Text('Movimientos', style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600))), const Icon(Icons.chevron_right)]),
          const SizedBox(height: 14),
          txs.when(
            loading: () => const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())),
            error: (e, _) => ErrorBox(e, onRetry: () => ref.invalidate(transactionsProvider)),
            data: (list) {
              final ledger = buildLedger(list).take(5).toList();
              if (ledger.isEmpty) return const EmptyBox('Aún no hay movimientos');
              return Column(children: [for (final e in ledger) LedgerRow(entry: e, categories: catById, accounts: accById, money: money)]);
            },
          ),
        ],
      ),
    );
  }
}

/// Una fila del libro de movimientos (movimiento simple o transferencia).
class LedgerRow extends StatelessWidget {
  const LedgerRow({super.key, required this.entry, required this.categories, required this.accounts, required this.money, this.onTap, this.onLongPress});
  final LedgerEntry entry;
  final Map<String, Category> categories;
  final Map<String, Account> accounts;
  final MoneyFormatter money;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    final date = DateFormat('d MMM', 'es').format(DateTime.parse(entry.date));
    if (entry.isTransfer) {
      final from = accounts[entry.out!.accountId];
      final to = accounts[entry.inn!.accountId];
      return EntryRow(
        title: entry.out!.description.isEmpty ? 'Transferencia' : entry.out!.description,
        subtitle: '$date · ${from?.name ?? '?'} → ${to?.name ?? '?'}',
        amount: money(entry.out!.amount, from?.currency ?? 'USD'),
        color: Theme.of(context).colorScheme.primary,
        icon: Icons.swap_horiz_rounded,
        onTap: onTap,
        onLongPress: onLongPress,
      );
    }
    final t = entry.tx!;
    final cat = t.categoryId == null ? null : categories[t.categoryId];
    final isIncome = t.isInflow;
    final acc = accounts[t.accountId];
    return EntryRow(
      title: t.description.isEmpty ? (cat?.name ?? 'Movimiento') : t.description,
      subtitle: '$date · ${t.loanDebtId != null ? 'Préstamo recibido' : cat?.name ?? acc?.name ?? ''}',
      amount: '${isIncome ? '+' : '−'}${money(t.amount, acc?.currency ?? 'USD')}',
      amountColor: isIncome ? Brand.income : Brand.expense,
      color: categoryColor(cat, isIncome ? Brand.income : Brand.expense),
      icon: categoryIcon(cat),
      onTap: onTap,
      onLongPress: onLongPress,
    );
  }
}
