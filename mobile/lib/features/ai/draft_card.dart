import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money/decimal.dart';
import '../../data/ai/drafts.dart';
import '../../data/ai/history.dart';
import '../../data/business.dart';
import '../../data/models.dart';
import '../../data/period.dart';
import '../../state/ai.dart';
import '../../state/data.dart';
import '../../ui/form_sheet.dart';
import '../../ui/widgets.dart';
import '../business/document_editor.dart';

/// Propuesta del asistente: se revisa (y corrige) antes de guardar.
class DraftCard extends ConsumerWidget {
  const DraftCard(this.draft, {super.key});
  final AiDraft draft;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final d = draft;
    final t = Theme.of(context).textTheme;
    final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
    Account? accountOf(String? id) => accounts.where((a) => a.id == id).firstOrNull;
    final account = accountOf(d.accountId), to = accountOf(d.toAccountId);
    final category = (ref.watch(categoriesProvider).value ?? const <Category>[]).where((c) => c.id == d.categoryId).firstOrNull;
    final chat = ref.read(chatProvider.notifier);
    final money = ref.watch(moneyProvider);
    final rows = switch (d.kind) {
      DraftKind.debt => [
          ('Nombre', d.description),
          ('Fecha', d.date),
          if (d.lender != null) ('Se le debe a', d.lender!),
          ('Dinero recibido en', account?.name ?? 'No entró a ninguna cuenta'),
        ],
      DraftKind.expense || DraftKind.income => [
          ('Descripción', d.description),
          ('Fecha', d.date),
          ('Cuenta', account?.name ?? '—'),
          ('Categoría', category?.name ?? 'Sin categoría'),
        ],
      DraftKind.transfer => [
          ('Desde', account?.name ?? '—'),
          ('Hacia', to?.name ?? '—'),
          if (to != null && to.currency != d.currency) ('Recibe', money(d.amountIn!, to.currency)),
          ('Descripción', d.description),
          ('Fecha', d.date),
        ],
      DraftKind.debtPayment => [
          ('Deuda', d.description),
          ('Desde', account?.name ?? '—'),
          if (d.interest != null) (d.interestEstimated ? 'Interés (estimado)' : 'Interés', money(d.interest!, d.currency)),
          ('Fecha', d.date),
        ],
      DraftKind.quote || DraftKind.invoice => [
          ('Cliente', d.doc!.clientId == null ? '${d.doc!.clientName} (no guardado)' : d.doc!.clientName),
          ('Fecha', d.date),
          if (d.doc!.dueDate != null) (d.kind == DraftKind.quote ? 'Válida hasta' : 'Vence', d.doc!.dueDate!),
          for (final i in d.doc!.items) ('${i.quantity} × ${money(i.unitPrice, d.currency)}', '${i.description}${i.discountPct == '0' ? '' : ' · desc. ${i.discountPct}%'}${i.taxPct == '0' ? '' : ' · imp. ${i.taxPct}%'}'),
          ('Impuestos', money(documentTotals(d.doc!.items).tax, d.currency)),
          if (d.doc!.notes.isNotEmpty) ('Notas', d.doc!.notes),
          if (d.doc!.terms.isNotEmpty) ('Condiciones', d.doc!.terms),
        ],
    };

    // Los documentos se corrigen en el mismo editor de Negocio; guardar allí cierra la propuesta.
    Future<void> edit() async {
      if (!d.kind.isDocument) {
        await showFormSheet(context, _DraftForm(d));
        return;
      }
      final messenger = ScaffoldMessenger.of(context);
      try {
        await ref.read(businessProvider.future);
      } catch (_) {
        messenger.showSnackBar(const SnackBar(content: Text('No se pudo cargar Negocio.')));
        return;
      }
      if (!context.mounted) return;
      final doc = d.doc!;
      final kind = d.kind == DraftKind.quote ? 'QUOTE' : 'INVOICE';
      final saved = await openEditor(
        context,
        kind: kind,
        issue: DateTime.parse(d.date),
        due: doc.dueDate == null ? null : DateTime.parse(doc.dueDate!),
        from: BizDoc(id: '', kind: kind, status: 'DRAFT', number: null, issueDate: d.date, dueDate: doc.dueDate, currency: d.currency, clientId: doc.clientId, revision: '0', issuer: const Party(), client: Party(name: doc.clientName), items: doc.items, notes: doc.notes, terms: doc.terms, paidAt: null),
      );
      if (saved == true) chat.markSaved(d.id);
    }

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SoftCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('${d.kind.label} · ${money(d.amount, d.currency)}', style: t.titleLarge),
          const SizedBox(height: 6),
          for (final (label, value) in rows) Text('$label: $value', style: t.bodyMedium),
          const SizedBox(height: 10),
          ...switch (d.status) {
            DraftStatus.pending => [
                FilledButton(onPressed: () => chat.confirm(d.id), child: Text(d.kind.isDocument ? 'Guardar borrador' : 'Guardar')),
                Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  TextButton(onPressed: edit, child: const Text('Editar')),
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

/// Propuesta de una conversación guardada: solo se muestra, para no registrarla dos veces.
class PastDraftCard extends ConsumerWidget {
  const PastDraftCard(this.draft, {super.key});
  final SavedDraft draft;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    final kind = DraftKind.values.where((k) => k.name == draft.kind).firstOrNull;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SoftCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${kind?.label ?? 'Propuesta'} · ${ref.watch(moneyProvider)(draft.amount, draft.currency)}', style: t.titleMedium),
          if (draft.description.isNotEmpty) Text(draft.description, style: t.bodyMedium),
          Text(switch (draft.status) { 'saved' => '✓ Guardado', 'discarded' => 'Descartado, no se guardó', _ => 'No se guardó' }, style: t.bodySmall),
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
  late String? _toAccountId = widget.draft.toAccountId;
  late final _amountIn = TextEditingController(text: widget.draft.amountIn);
  late final _interest = TextEditingController(text: widget.draft.interest);

  @override
  void dispose() {
    _amount.dispose();
    _description.dispose();
    _amountIn.dispose();
    _interest.dispose();
    super.dispose();
  }

  bool get _crossCurrency {
    final accounts = ref.read(accountsProvider).value ?? const <Account>[];
    final from = accounts.where((a) => a.id == _accountId).firstOrNull, to = accounts.where((a) => a.id == _toAccountId).firstOrNull;
    return from != null && to != null && from.currency != to.currency;
  }

  Future<String?> _apply() async {
    final d = widget.draft;
    final amount = parseDecimalInput(_amount.text);
    if (amount == null || compareDecimals(amount, '0') <= 0) return 'El monto debe ser mayor que cero';
    final payment = d.kind == DraftKind.debtPayment, transfer = d.kind == DraftKind.transfer;
    if (!payment && _description.text.trim().isEmpty) return 'Escribe una descripción';
    if (_accountId == null && d.kind != DraftKind.debt) return 'Elige una cuenta';
    String? amountIn, interest;
    if (transfer) {
      if (_toAccountId == null || _toAccountId == _accountId) return 'Elige una cuenta de destino distinta';
      amountIn = _crossCurrency ? parseDecimalInput(_amountIn.text) : amount;
      if (amountIn == null || compareDecimals(amountIn, '0') <= 0) return 'Escribe cuánto recibe la cuenta de destino';
    }
    if (payment && _interest.text.trim().isNotEmpty) {
      interest = parseDecimalInput(_interest.text);
      if (interest == null || compareDecimals(interest, '0') < 0 || compareDecimals(interest, amount) > 0) return 'El interés no puede ser negativo ni superar el pago';
    }
    final account = (ref.read(accountsProvider).value ?? const <Account>[]).where((a) => a.id == _accountId).firstOrNull;
    ref.read(chatProvider.notifier).update(AiDraft(
          id: d.id,
          kind: d.kind,
          amount: amount,
          date: todayIso(_date),
          description: payment ? d.description : _description.text.trim(),
          currency: d.kind == DraftKind.debt || payment ? d.currency : account?.currency ?? d.currency,
          accountId: _accountId,
          categoryId: _categoryId,
          lender: d.lender,
          debtKind: d.debtKind,
          toAccountId: _toAccountId,
          amountIn: amountIn,
          debtId: d.debtId,
          interest: interest,
          interestEstimated: d.interestEstimated && interest == d.interest,
        ));
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final d = widget.draft;
    final debt = d.kind == DraftKind.debt, transfer = d.kind == DraftKind.transfer, payment = d.kind == DraftKind.debtPayment;
    final movement = d.kind == DraftKind.expense || d.kind == DraftKind.income;
    final all = ref.watch(accountsProvider).value ?? const <Account>[];
    final accounts = [
      for (final a in all)
        if (transfer
            ? !a.archived
            : payment
                ? !a.archived && a.currency == d.currency
                : accountAllows(a, debt ? DraftKind.income : d.kind) && (!debt || a.currency == d.currency))
          a,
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
        if (!payment) ...[
          TextField(controller: _description, decoration: InputDecoration(labelText: debt ? 'Nombre' : 'Descripción')),
          gap(),
        ],
        DropdownButtonFormField<String?>(
          initialValue: _accountId,
          isExpanded: true,
          decoration: InputDecoration(labelText: debt ? 'Dinero recibido en' : transfer || payment ? 'Desde la cuenta' : 'Cuenta'),
          items: [
            if (debt) const DropdownMenuItem(value: null, child: Text('Ninguna')),
            for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.name)),
          ],
          onChanged: (v) => setState(() => _accountId = v),
        ),
        if (transfer) ...[
          gap(),
          DropdownButtonFormField<String?>(
            initialValue: _toAccountId,
            isExpanded: true,
            decoration: const InputDecoration(labelText: 'Hacia la cuenta'),
            items: [for (final a in accounts) DropdownMenuItem(value: a.id, child: Text(a.name))],
            onChanged: (v) => setState(() => _toAccountId = v),
          ),
          if (_crossCurrency) ...[gap(), amountField(_amountIn, 'Recibe la cuenta de destino')],
        ],
        if (payment) ...[gap(), amountField(_interest, 'De ese pago, interés (opcional)', prefix: d.currency)],
        if (movement) ...[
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
