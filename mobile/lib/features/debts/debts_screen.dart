import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/decimal.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models.dart';
import '../../state/data.dart';
import '../../ui/widgets.dart';
import '../attachments/attachments_sheet.dart';
import 'debt_sheets.dart';

String debtKindLabel(String kind) => switch (kind) {
      'PERSONAL_LOAN' => 'Préstamo personal',
      'MORTGAGE' => 'Hipoteca',
      'CAR_LOAN' => 'Préstamo de auto',
      'TAX' => 'Impuestos',
      'CREDIT_CARD_BALANCE' => 'Saldo de tarjeta',
      'FAMILY_OR_FRIEND' => 'Familia o amigos',
      _ => 'Otra deuda',
    };

class DebtsScreen extends ConsumerWidget {
  const DebtsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final debts = ref.watch(debtsProvider);
    final money = ref.watch(moneyProvider);
    final base = ref.watch(repositoryProvider)?.baseCurrency ?? 'USD';
    final canWrite = ref.watch(repositoryProvider)?.household.canWrite ?? false;
    return ScreenScaffold(
      title: 'Deudas',
      floating: canWrite ? FloatingActionButton(heroTag: 'debt-add', backgroundColor: Brand.indigo, foregroundColor: Colors.white, shape: const CircleBorder(), onPressed: () => showDebtForm(context), child: const Icon(Icons.add, size: 30)) : null,
      onRefresh: () async {
        ref.invalidate(debtsProvider);
        await ref.read(debtsProvider.future);
      },
      children: [
        debts.view(
          retry: () => ref.invalidate(debtsProvider),
          data: (list) {
            final active = list.where((d) => d.isActive).toList()..sort((a, b) => compareDecimals(b.balance, a.balance));
            if (list.isEmpty) return const EmptyBox('No tienes deudas registradas');
            final total = addDecimals([for (final d in active.where((d) => d.currency == base)) d.balance]);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(child: AmountPill(label: 'Debes en total ($base)', value: money(total, base), kind: PillKind.expense)),
                const SizedBox(height: 24),
                for (final d in active) _DebtCard(debt: d, money: money, canWrite: canWrite),
                if (list.length != active.length) ...[
                  const SectionHeader('Cerradas'),
                  for (final d in list.where((d) => !d.isActive)) _DebtCard(debt: d, money: money, canWrite: canWrite),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}

class _DebtCard extends StatelessWidget {
  const _DebtCard({required this.debt, required this.money, required this.canWrite});
  final bool canWrite;
  final Debt debt;
  final MoneyFormatter money;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final paid = ratioOf(subDecimals(debt.originalAmount, debt.balance), debt.originalAmount).clamp(0, 1).toDouble();
    final rate = debt.annualRate == null ? null : '${(double.parse(debt.annualRate!) * 100).toStringAsFixed(2)} % anual';
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: SoftCard(
        onTap: () => _showDetail(context),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(child: Text(debt.name, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600))),
              Text(money(debt.balance, debt.currency), style: t.titleMedium?.copyWith(color: Brand.expense)),
            ]),
            const SizedBox(height: 4),
            Text([debtKindLabel(debt.kind), if (debt.lender != null && debt.lender!.isNotEmpty) debt.lender!, ?rate].join(' · '), style: t.bodySmall),
            const SizedBox(height: 12),
            ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: paid, minHeight: 10, color: Brand.income, backgroundColor: surfaceTint(context))),
            const SizedBox(height: 6),
            Text('Pagado ${(paid * 100).round()} % de ${money(debt.originalAmount, debt.currency)}', style: t.bodySmall),
            ?(debt.minimumPayment == null ? null : Text('Pago mínimo ${money(debt.minimumPayment!, debt.currency)}${debt.paymentDay != null ? ' · día ${debt.paymentDay}' : ''}', style: t.bodySmall)),
          ],
        ),
      ),
    );
  }

  void _showDetail(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (sheet) {
        final t = Theme.of(sheet).textTheme;
        final payments = [...debt.payments]..sort((a, b) => b.date.compareTo(a.date));
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * .8),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
              shrinkWrap: true,
              children: [
                Text(debt.name, style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
                Text('Saldo ${money(debt.balance, debt.currency)}', style: t.titleMedium?.copyWith(color: Brand.expense)),
                const SizedBox(height: 16),
                if (canWrite) ...[
                  FilledButton.icon(onPressed: () { Navigator.pop(sheet); showDebtPayment(context, debt); }, icon: const Icon(Icons.payments_outlined), label: const Text('Registrar pago')),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(onPressed: () { Navigator.pop(sheet); showDebtForm(context, debt: debt); }, icon: const Icon(Icons.edit_outlined), label: const Text('Editar deuda')),
                  const SizedBox(height: 8),
                ],
                OutlinedButton.icon(onPressed: () { Navigator.pop(sheet); showAttachments(context, debtId: debt.id); }, icon: const Icon(Icons.attach_file), label: const Text('Comprobantes')),
                const SizedBox(height: 16),
                Text('Pagos', style: t.titleMedium),
                if (payments.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('Aún no hay pagos registrados')),
                for (final p in payments)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(money(p.amount, debt.currency)),
                    subtitle: Text('${p.date}${p.interestPart != null ? ' · interés ${money(p.interestPart!, debt.currency)}' : ''}'),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
