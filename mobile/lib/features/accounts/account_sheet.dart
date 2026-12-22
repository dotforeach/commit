import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/money/decimal.dart';
import '../../data/models.dart';
import '../../state/data.dart';
import '../../ui/category_style.dart';
import '../../ui/form_sheet.dart';

Future<void> showAccountSheet(BuildContext context, {Account? account}) => showFormSheet(context, AccountSheet(account: account));

/// Alta y edición de una cuenta (nombre, tipo, moneda, saldo inicial; tarjetas con cierre y vencimiento).
class AccountSheet extends ConsumerStatefulWidget {
  const AccountSheet({super.key, this.account});
  final Account? account;
  @override
  ConsumerState<AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends ConsumerState<AccountSheet> {
  late final _name = TextEditingController(text: widget.account?.name);
  late final _balance = TextEditingController(text: widget.account?.initialBalance ?? '0');
  late final _institution = TextEditingController(text: widget.account?.institution);
  late final _limit = TextEditingController(text: widget.account?.card?.creditLimit);
  late final _lastFour = TextEditingController(text: widget.account?.card?.lastFour);
  late AccountType _type = widget.account?.type ?? AccountType.checking;
  late String _currency = widget.account?.currency ?? ref.read(repositoryProvider)!.baseCurrency;
  late bool _inNetWorth = widget.account?.includeInNetWorth ?? true;
  late int _closing = widget.account?.card?.closingDay ?? 25;
  late int _due = widget.account?.card?.dueDay ?? 10;

  @override
  void dispose() {
    for (final c in [_name, _balance, _institution, _limit, _lastFour]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<String?> _save() async {
    if (_name.text.trim().isEmpty) return 'Ponle un nombre a la cuenta';
    final balance = parseDecimalInput(_balance.text);
    if (balance == null) return 'El saldo inicial no es un monto válido';
    String? limit;
    if (_type == AccountType.creditCard && _limit.text.trim().isNotEmpty) {
      limit = parseDecimalInput(_limit.text);
      if (limit == null) return 'El límite de crédito no es un monto válido';
    }
    final draft = AccountDraft(
      name: _name.text.trim(),
      type: _type,
      currency: _currency,
      initialBalance: balance,
      institution: _institution.text.trim().isEmpty ? null : _institution.text.trim(),
      color: widget.account?.color,
      includeInNetWorth: _inNetWorth,
      card: _type == AccountType.creditCard ? CardInfo(closingDay: _closing, dueDay: _due, lastFour: _lastFour.text.trim().isEmpty ? null : _lastFour.text.trim(), creditLimit: limit, network: widget.account?.card?.network) : null,
    );
    final repo = ref.read(repositoryProvider)!;
    if (widget.account == null) {
      await repo.createAccount(draft);
    } else {
      await repo.updateAccount(widget.account!, draft);
    }
    ref.invalidate(accountsProvider);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.account != null;
    final currencies = ref.watch(currenciesProvider).value?.keys.toList() ?? [_currency];
    if (!currencies.contains(_currency)) currencies.add(_currency);
    final liability = _type == AccountType.creditCard || _type == AccountType.loan;
    return FormSheet(
      title: editing ? 'Editar cuenta' : 'Nueva cuenta',
      onSave: _save,
      onDelete: editing
          ? () async {
              await ref.read(repositoryProvider)!.deleteAccount(widget.account!);
              ref.invalidate(accountsProvider);
              ref.invalidate(transactionsProvider);
            }
          : null,
      deleteConfirm: 'Se elimina la cuenta. Si tiene movimientos, el servidor no lo permitirá: en ese caso archívala.',
      children: [
        TextField(controller: _name, autofocus: !editing, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Nombre')),
        gap(),
        DropdownButtonFormField<AccountType>(
          initialValue: _type,
          decoration: const InputDecoration(labelText: 'Tipo'),
          items: [for (final t in AccountType.values) DropdownMenuItem(value: t, child: Row(children: [Icon(accountIcon(t), size: 20), const SizedBox(width: 10), Text(accountTypeLabel(t))]))],
          onChanged: editing ? null : (v) => setState(() => _type = v!),
        ),
        gap(),
        DropdownButtonFormField<String>(
          initialValue: _currency,
          decoration: const InputDecoration(labelText: 'Moneda'),
          items: [for (final c in currencies) DropdownMenuItem(value: c, child: Text(c))],
          onChanged: editing ? null : (v) => setState(() => _currency = v!),
        ),
        gap(),
        amountField(_balance, liability ? 'Deuda inicial' : 'Saldo inicial', prefix: _currency),
        gap(),
        TextField(controller: _institution, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Banco o institución (opcional)')),
        if (_type == AccountType.creditCard) ...[
          gap(),
          amountField(_limit, 'Límite de crédito (opcional)', prefix: _currency),
          gap(),
          TextField(controller: _lastFour, keyboardType: TextInputType.number, maxLength: 4, decoration: const InputDecoration(labelText: 'Últimos 4 dígitos (opcional)', counterText: '')),
          gap(),
          Row(children: [
            Expanded(child: _dayPicker('Día de cierre', _closing, (v) => setState(() => _closing = v))),
            const SizedBox(width: 12),
            Expanded(child: _dayPicker('Día de pago', _due, (v) => setState(() => _due = v))),
          ]),
        ],
        SwitchListTile(contentPadding: EdgeInsets.zero, title: const Text('Incluir en el patrimonio'), value: _inNetWorth, onChanged: (v) => setState(() => _inNetWorth = v)),
        if (editing)
          OutlinedButton.icon(
            icon: Icon(widget.account!.archived ? Icons.unarchive_outlined : Icons.archive_outlined),
            label: Text(widget.account!.archived ? 'Desarchivar' : 'Archivar'),
            onPressed: () async {
              final a = widget.account!;
              await ref.read(repositoryProvider)!.updateAccount(
                    a,
                    AccountDraft(name: a.name, type: a.type, currency: a.currency, initialBalance: a.initialBalance, institution: a.institution, color: a.color, includeInNetWorth: a.includeInNetWorth, card: a.card),
                    archived: !a.archived,
                  );
              ref.invalidate(accountsProvider);
              if (context.mounted) Navigator.pop(context, true);
            },
          ),
      ],
    );
  }

  Widget _dayPicker(String label, int value, ValueChanged<int> onChanged) => DropdownButtonFormField<int>(
        initialValue: value,
        decoration: InputDecoration(labelText: label),
        items: [for (var d = 1; d <= 31; d++) DropdownMenuItem(value: d, child: Text('$d'))],
        onChanged: (v) => onChanged(v!),
      );
}
