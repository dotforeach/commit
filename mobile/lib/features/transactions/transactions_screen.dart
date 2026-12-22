import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/api/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../data/models.dart';
import '../../state/data.dart';
import '../../ui/widgets.dart';
import '../home/home_screen.dart';
import 'add_transaction_sheet.dart';

class TransactionsScreen extends ConsumerStatefulWidget {
  const TransactionsScreen({super.key});
  @override
  ConsumerState<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends ConsumerState<TransactionsScreen> {
  String? _accountFilter;
  String _query = '';

  Future<void> _delete(LedgerEntry e) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Eliminar movimiento'),
        content: Text(e.isTransfer ? 'Se eliminará la transferencia completa (salida y entrada).' : 'Este movimiento se eliminará de todos tus dispositivos.'),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')), TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Eliminar'))],
      ),
    );
    if (ok != true) return;
    try {
      await ref.read(repositoryProvider)!.deleteTransaction(e.tx ?? e.out!);
      ref.invalidate(transactionsProvider);
    } on ApiException catch (err) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final txs = ref.watch(transactionsProvider);
    final cats = {for (final c in ref.watch(categoriesProvider).value ?? const <Category>[]) c.id: c};
    final accList = ref.watch(accountsProvider).value ?? const <Account>[];
    final accs = {for (final a in accList) a.id: a};
    final money = ref.watch(moneyProvider);
    final canWrite = ref.watch(repositoryProvider)?.household.canWrite ?? false;

    return ScreenScaffold(
      title: 'Movimientos',
      onRefresh: () async {
        ref.invalidate(transactionsProvider);
        await ref.read(transactionsProvider.future);
      },
      floating: canWrite
          ? FloatingActionButton(heroTag: 'tx-add', backgroundColor: Brand.indigo, foregroundColor: Colors.white, shape: const CircleBorder(), onPressed: () => showAddTransaction(context), child: const Icon(Icons.add, size: 30))
          : null,
      children: [
        TextField(onChanged: (v) => setState(() => _query = v.toLowerCase()), decoration: const InputDecoration(hintText: 'Buscar', prefixIcon: Icon(Icons.search))),
        const SizedBox(height: 12),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: const Text('Todas'), selected: _accountFilter == null, onSelected: (_) => setState(() => _accountFilter = null))),
              for (final a in accList.where((a) => !a.archived))
                Padding(padding: const EdgeInsets.only(right: 8), child: ChoiceChip(label: Text(a.name), selected: _accountFilter == a.id, onSelected: (_) => setState(() => _accountFilter = a.id))),
            ],
          ),
        ),
        const SizedBox(height: 8),
        txs.view(
          retry: () => ref.invalidate(transactionsProvider),
          data: (list) {
            final entries = buildLedger(list).where((e) {
              final inAccount = _accountFilter == null || (e.tx?.accountId == _accountFilter) || e.out?.accountId == _accountFilter || e.inn?.accountId == _accountFilter;
              if (!inAccount) return false;
              if (_query.isEmpty) return true;
              final t = e.tx ?? e.out!;
              return t.description.toLowerCase().contains(_query) || (cats[t.categoryId]?.name.toLowerCase().contains(_query) ?? false);
            }).toList();
            if (entries.isEmpty) return const Padding(padding: EdgeInsets.only(top: 24), child: EmptyBox('No hay movimientos'));
            return Column(
              children: [
                for (final e in entries)
                  LedgerRow(
                    entry: e,
                    categories: cats,
                    accounts: accs,
                    money: money,
                    onTap: canWrite && !e.isTransfer && e.tx!.debtId == null && e.tx!.installmentPlanId == null && e.tx!.loanDebtId == null ? () => showEditTransaction(context, e.tx!) : null,
                    onLongPress: canWrite ? () => _delete(e) : null,
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
