import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/decimal.dart';
import '../../data/ai/drafts.dart';
import '../../data/models.dart';
import '../../data/period.dart';
import '../../state/ai.dart';
import '../../state/data.dart';
import '../../ui/form_sheet.dart';
import '../../ui/widgets.dart';

/// Propuesta del asistente: se revisa (y corrige) antes de guardar.
class DraftCard extends ConsumerWidget {
  const DraftCard(this.draft, {super.key});
  final AiDraft draft;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = draft;
    final t = Theme.of(context).textTheme;
    final account = (ref.watch(accountsProvider).value ?? const <Account>[]).where((a) => a.id == d.accountId).firstOrNull;
    final category = (ref.watch(categoriesProvider).value ?? const <Category>[]).where((c) => c.id == d.categoryId).firstOrNull;
    final chat = ref.read(chatProvider.notifier);
    final rows = [
      (d.kind == DraftKind.debt ? 'Nombre' : 'Descripción', d.description),
      ('Fecha', d.date),
      if (d.kind == DraftKind.debt) ...[
        if (d.lender != null) ('Se le debe a', d.lender!),
        ('Dinero recibido en', account?.name ?? 'No entró a ninguna cuenta'),
      ] else ...[
        ('Cuenta', account?.name ?? '—'),
        ('Categoría', category?.name ?? 'Sin categoría'),
      ],
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SoftCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${d.kind.label} · ${ref.watch(moneyProvider)(d.amount, d.currency)}', style: t.titleLarge),
          const SizedBox(height: 6),
          for (final (label, value) in rows) Text('$label: $value', style: t.bodyMedium),
          const SizedBox(height: 10),
          ...switch (d.status) {
            DraftStatus.pending => [
                FilledButton(onPressed: () => chat.confirm(d.id), child: const Text('Guardar')),
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  TextButton(onPressed: () => showFormSheet(context, _DraftForm(d)), child: const Text('Editar')),
                  TextButton(onPressed: () => chat.discard(d.id), child: const Text('Descartar')),
                ]),
              ],
            DraftStatus.saving => [const Center(child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)))],
            DraftStatus.saved => [Text('✓ Guardado', style: t.titleSmall)],
            DraftStatus.discarded => [Text('Descartado, no se guardó', style: t.bodySmall)],
          },
          if (d.note != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(d.note!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        ]),
      ),
    );
  }
}

class _DraftForm extends ConsumerStatefulWidget {
  const _DraftForm(this.draft);
  final AiDraft draft;
  @override
  ConsumerState<_DraftForm> createState() => _DraftFormState();
}

class _DraftFormState extends ConsumerState<_DraftForm> {
  late final _amount = TextEditingController(text: widget.draft.amount);
  late final _description = TextEditingController(text: widget.draft.description);
  late DateTime _date = DateTime.parse(widget.draft.date);
  late String? _accountId = widget.draft.accountId;
  late String? _categoryId = widget.draft.categoryId;

  @override
  void dispose() {
    _amount.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<String?> _apply() async {
    final d = widget.draft;
    final amount = parseDecimalInput(_amount.text);
    if (amount == null || compareDecimals(amount, '0') <= 0) return 'El monto debe ser mayor que cero';
    if (_description.text.trim().isEmpty) return 'Escribe una descripción';
    if (_accountId == null && d.kind != DraftKind.debt) return 'Elige una cuenta';
    final account = (ref.read(accountsProvider).value ?? const <Account>[]).where((a) => a.id == _accountId).firstOrNull;
    ref.read(chatProvider.notifier).update(AiDraft(
          id: d.id,
          kind: d.kind,
          amount: amount,
          date: todayIso(_date),
          description: _description.text.trim(),
          currency: d.kind == DraftKind.debt ? d.currency : account?.currency ?? d.currency,
          accountId: _accountId,
          categoryId: _categoryId,
          lender: d.lender,
          debtKind: d.debtKind,
        ));
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.draft;
    final debt = d.kind == DraftKind.debt;
    final accounts = [
      for (final a in ref.watch(accountsProvider).value ?? const <Account>[])
        if (accountAllows(a, debt ? DraftKind.income : d.kind) && (!debt || a.currency == d.currency)) a,
    ];
    final categories = [
      for (final c in ref.watch(categoriesProvider).value ?? const <Category>[])
        if (!c.archived && c.isIncome == (d.kind == DraftKind.income)) c,
    ];
    return FormSheet(
      title: 'Editar ${d.kind.label.toLowerCase()}',
      saveLabel: 'Aplicar cambios',
      onSave: _apply,
      children: [
        amountField(_amount, 'Monto'),
        gap(),
        TextField(controller: _description, decoration: InputDecoration(labelText: debt ? 'Nombre' : 'Descripción')),
        gap(),
        DropdownButtonFormField<String?>(
          initialValue: _accountId,
          isExpanded: true,
          decoration: InputDecoration(labelText: debt ? 'Dinero recibido en' : 'Cuenta'),
          items: [
            if (debt) const DropdownMenuItem(value: null, child: Text('Ninguna')),
            for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.name)),
          ],
          onChanged: (v) => _accountId = v,
        ),
        if (!debt) ...[
          gap(),
          DropdownButtonFormField<String?>(
            initialValue: _categoryId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Categoría'),
            items: [
              const DropdownMenuItem(value: null, child: Text('Sin categoría')),
              for (final c in categories) DropdownMenuItem(value: c.id, child: Text(c.name)),
            ],
            onChanged: (v) => _categoryId = v,
          ),
        ],
        DateField(label: 'Fecha', value: _date, onChanged: (v) => setState(() => _date = v!)),
      ],
    );
  }
}
