import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/api/api_client.dart';
import '../../core/money/decimal.dart';
import '../../data/models.dart';
import '../../data/period.dart';
import '../../state/data.dart';
import '../attachments/attachments_sheet.dart';

/// [prefill]: datos ya conocidos (p. ej. de un comprobante); la persona los revisa antes de guardar.
Future<void> showAddTransaction(BuildContext context, {TxType initial = TxType.expense, ({String? amount, String? description, String? date})? prefill}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => AddTransactionSheet(initial: initial, prefill: prefill),
    );

/// Edita un ingreso, gasto o ajuste (las transferencias se eliminan y se vuelven a crear).
Future<void> showEditTransaction(BuildContext context, Transaction t) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => AddTransactionSheet(initial: t.type, existing: t),
    );

/// Alta de un gasto, ingreso o transferencia. El monto, la descripción y las notas se cifran aquí.
class AddTransactionSheet extends ConsumerStatefulWidget {
  const AddTransactionSheet({super.key, required this.initial, this.existing, this.prefill});
  final TxType initial;
  final ({String? amount, String? description, String? date})? prefill;
  final Transaction? existing;
  @override
  ConsumerState<AddTransactionSheet> createState() => _AddTransactionSheetState();
}

class _AddTransactionSheetState extends ConsumerState<AddTransactionSheet> {
  late TxType _type = widget.initial;
  late final _amount = TextEditingController(text: widget.existing?.amount ?? widget.prefill?.amount);
  final _amountIn = TextEditingController();
  late final _description = TextEditingController(text: widget.existing?.description ?? widget.prefill?.description);
  late String? _accountId = widget.existing?.accountId;
  String? _toAccountId;
  late String? _categoryId = widget.existing?.categoryId;
  late DateTime _date = widget.existing != null ? DateTime.parse(widget.existing!.date) : (DateTime.tryParse(widget.prefill?.date ?? '') ?? DateTime.now());
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _amountIn.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _save(List<Account> accounts) async {
    final repo = ref.read(repositoryProvider);
    if (repo == null) return;
    final amount = parseDecimalInput(_amount.text);
    if (amount == null || compareDecimals(amount, '0') <= 0) {
      setState(() => _error = 'Escribe un monto válido, mayor que cero');
      return;
    }
    if (_accountId == null) {
      setState(() => _error = 'Elige una cuenta');
      return;
    }
    final date = todayIso(_date);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_type == TxType.transferOut) {
        if (_toAccountId == null || _toAccountId == _accountId) {
          setState(() => _error = 'Elige una cuenta de destino distinta');
          return;
        }
        final from = accounts.firstWhere((a) => a.id == _accountId);
        final to = accounts.firstWhere((a) => a.id == _toAccountId);
        var amountIn = amount;
        if (from.currency != to.currency) {
          final parsed = parseDecimalInput(_amountIn.text);
          if (parsed == null || compareDecimals(parsed, '0') <= 0) {
            setState(() => _error = 'Escribe cuánto recibe la cuenta de destino (${to.currency})');
            return;
          }
          amountIn = parsed;
        }
        await repo.createTransfer(fromAccountId: from.id, toAccountId: to.id, date: date, amountOut: amount, amountIn: amountIn, description: _description.text.trim());
      } else if (widget.existing != null) {
        await repo.updateTransaction(widget.existing!, type: _type, accountId: _accountId!, categoryId: _categoryId, date: date, amount: amount, description: _description.text.trim(), notes: widget.existing!.notes);
      } else {
        await repo.createTransaction(type: _type, accountId: _accountId!, categoryId: _categoryId, date: date, amount: amount, description: _description.text.trim());
      }
      ref.invalidate(transactionsProvider);
      if (mounted) Navigator.pop(context);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'No se pudo guardar: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final accounts = (ref.watch(accountsProvider).value ?? const <Account>[]).where((a) => !a.archived).toList();
    final cats = (ref.watch(categoriesProvider).value ?? const <Category>[]).where((c) => !c.archived && c.kind == (_type == TxType.income ? 'INCOME' : 'EXPENSE')).toList()
      ..sort((a, b) => a.name.compareTo(b.name));
    final isTransfer = _type == TxType.transferOut;
    final from = accounts.where((a) => a.id == _accountId).firstOrNull;
    final to = accounts.where((a) => a.id == _toAccountId).firstOrNull;
    final crossCurrency = isTransfer && from != null && to != null && from.currency != to.currency;
    final canWrite = ref.watch(repositoryProvider)?.household.canWrite ?? false;

    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, MediaQuery.viewInsetsOf(context).bottom + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.existing != null) Padding(padding: const EdgeInsets.only(bottom: 12), child: Text('Editar movimiento', style: Theme.of(context).textTheme.titleLarge)),
            if (widget.existing == null || (_type != TxType.adjustmentIn && _type != TxType.adjustmentOut))
            SegmentedButton<TxType>(
              segments: [
                const ButtonSegment(value: TxType.expense, label: Text('Gasto')),
                const ButtonSegment(value: TxType.income, label: Text('Ingreso')),
                if (widget.existing == null) const ButtonSegment(value: TxType.transferOut, label: Text('Transf.')),
              ],
              selected: {_type},
              onSelectionChanged: (s) => setState(() {
                _type = s.first;
                _categoryId = null;
              }),
            ),
            const SizedBox(height: 18),
            TextField(controller: _amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), autofocus: widget.existing == null, decoration: InputDecoration(labelText: 'Monto', prefixText: from == null ? null : '${from.currency}  ')),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: _accountId,
              isExpanded: true,
              decoration: InputDecoration(labelText: isTransfer ? 'Desde la cuenta' : 'Cuenta'),
              items: [for (final a in accounts) DropdownMenuItem(value: a.id, child: Text('${a.name} (${a.currency})'))],
              onChanged: (v) => setState(() => _accountId = v),
            ),
            if (isTransfer) ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _toAccountId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Hacia la cuenta'),
                items: [for (final a in accounts.where((a) => a.id != _accountId)) DropdownMenuItem(value: a.id, child: Text('${a.name} (${a.currency})'))],
                onChanged: (v) => setState(() => _toAccountId = v),
              ),
              if (crossCurrency) ...[
                const SizedBox(height: 12),
                TextField(controller: _amountIn, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'Monto que recibe', prefixText: '${to.currency}  ')),
              ],
            ] else ...[
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _categoryId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Categoría'),
                items: [for (final c in cats) DropdownMenuItem(value: c.id, child: Text(c.name))],
                onChanged: (v) => setState(() => _categoryId = v),
              ),
            ],
            const SizedBox(height: 12),
            TextField(controller: _description, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Descripción')),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 6),
              leading: const Icon(Icons.event_outlined),
              title: Text(DateFormat("EEEE d 'de' MMMM", 'es').format(_date)),
              onTap: () async {
                final d = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2000), lastDate: DateTime.now().add(const Duration(days: 365)));
                if (d != null) setState(() => _date = d);
              },
            ),
            if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
            if (!canWrite) const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('Tienes acceso de solo lectura en este hogar.')),
            FilledButton(onPressed: _busy || !canWrite ? null : () => _save(accounts), child: _busy ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : const Text('Guardar')),
            if (widget.existing != null) TextButton.icon(onPressed: () => showAttachments(context, transactionId: widget.existing!.id), icon: const Icon(Icons.attach_file), label: const Text('Comprobantes')),
          ],
        ),
      ),
    );
  }
}
