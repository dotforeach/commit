import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/money/decimal.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models.dart';
import '../../state/data.dart';
import '../../ui/category_style.dart';
import '../../ui/widgets.dart';
import 'account_sheet.dart';

class AccountsScreen extends ConsumerWidget {
  const AccountsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = ref.watch(accountsProvider);
    final txs = ref.watch(transactionsProvider);
    final money = ref.watch(moneyProvider);
    final base = ref.watch(repositoryProvider)?.baseCurrency ?? 'USD';

    final canWrite = ref.watch(repositoryProvider)?.household.canWrite ?? false;
    return ScreenScaffold(
      title: 'Cuentas',
      floating: canWrite ? FloatingActionButton(heroTag: 'acc-add', backgroundColor: Brand.indigo, foregroundColor: Colors.white, shape: const CircleBorder(), onPressed: () => showAccountSheet(context), child: const Icon(Icons.add, size: 30)) : null,
      onRefresh: () async {
        refreshAll(ref);
        await ref.read(transactionsProvider.future);
      },
      children: [
        accounts.view(
          retry: () => ref.invalidate(accountsProvider),
          data: (list) {
            if (!txs.hasValue) return const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()));
            final balances = computeBalances(list, txs.requireValue);
            final active = list.where((a) => !a.archived).toList();
            // Patrimonio en la moneda base (las demás monedas se muestran en su fila).
            final inBase = active.where((a) => a.currency == base && a.includeInNetWorth);
            final net = addDecimals([for (final a in inBase) a.isLiability ? negateDecimal(balances[a.id]!) : balances[a.id]!]);
            final archived = list.where((a) => a.archived).toList();
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(child: AmountPill(label: 'Patrimonio ($base)', value: money(net, base), kind: isNegative(net) ? PillKind.expense : PillKind.neutral)),
                const SizedBox(height: 24),
                if (active.isEmpty) const EmptyBox('No hay cuentas'),
                for (final a in active) _AccountRow(account: a, balance: balances[a.id]!, money: money, onTap: a.type == AccountType.creditCard && a.card != null ? () => context.push('/tarjeta/${a.id}') : (canWrite ? () => showAccountSheet(context, account: a) : null)),
                if (archived.isNotEmpty) ...[
                  const SectionHeader('Archivadas'),
                  for (final a in archived) _AccountRow(account: a, balance: balances[a.id]!, money: money, onTap: a.type == AccountType.creditCard && a.card != null ? () => context.push('/tarjeta/${a.id}') : (canWrite ? () => showAccountSheet(context, account: a) : null)),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}

class _AccountRow extends StatelessWidget {
  const _AccountRow({required this.account, required this.balance, required this.money, this.onTap});
  final VoidCallback? onTap;
  final Account account;
  final String balance;
  final MoneyFormatter money;

  @override
  Widget build(BuildContext context) {
    final debt = account.isLiability;
    return EntryRow(
      title: account.name,
      subtitle: '${accountTypeLabel(account.type)}${account.institution != null && account.institution!.isNotEmpty ? ' · ${account.institution}' : ''}${debt ? ' · deuda' : ''}',
      amount: money(balance, account.currency),
      amountColor: debt ? Brand.expense : (isNegative(balance) ? Brand.expense : null),
      color: parseHex(account.color) ?? Theme.of(context).colorScheme.primary,
      icon: accountIcon(account.type),
      onTap: onTap,
    );
  }
}
