import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/business.dart';
import '../../data/period.dart';
import '../../state/data.dart';
import '../../ui/form_sheet.dart';
import 'business_screen.dart';

/// Abre el editor de un borrador: nuevo, de otro documento (cotización → cobro) o existente.
/// Devuelve `true` si se guardó.
Future<bool?> openEditor(BuildContext context, {required String kind, BizDoc? doc, BizDoc? from, DateTime? issue, DateTime? due}) =>
    Navigator.of(context).push(MaterialPageRoute<bool>(fullscreenDialog: true, builder: (_) => DocumentEditor(kind: kind, doc: doc, from: from, issue: issue, due: due)));

class _ItemCtl {
  _ItemCtl(DocItem i)
      : description = TextEditingController(text: i.description),
        quantity = TextEditingController(text: i.quantity),
        unitPrice = TextEditingController(text: i.unitPrice),
        discount = TextEditingController(text: i.discountPct),
        tax = TextEditingController(text: i.taxPct);
  final TextEditingController description, quantity, unitPrice, discount, tax;
  DocItem get item => DocItem(description: description.text, quantity: quantity.text, unitPrice: unitPrice.text, discountPct: discount.text, taxPct: tax.text);
  void dispose() {
    for (final c in [description, quantity, unitPrice, discount, tax]) {
      c.dispose();
    }
  }
}

class DocumentEditor extends ConsumerStatefulWidget {
  const DocumentEditor({super.key, required this.kind, this.doc, this.from, this.issue, this.due});
  final String kind;
  final BizDoc? doc, from;

  /// Fechas iniciales de un documento nuevo (si vienen dadas).
  final DateTime? issue, due;
  @override
  ConsumerState<DocumentEditor> createState() => _DocumentEditorState();
}

class _DocumentEditorState extends ConsumerState<DocumentEditor> {
  late final BizDoc? _src = widget.doc ?? widget.from;
  String? _clientId;
  late final _clientName = TextEditingController(text: _src?.client.name ?? '');
  late String _currency = _src?.currency ?? ref.read(repositoryProvider)!.baseCurrency;
  late DateTime _issue = widget.doc == null ? widget.issue ?? DateTime.now() : DateTime.parse(widget.doc!.issueDate);
  late DateTime? _due = widget.doc?.dueDate != null ? DateTime.parse(widget.doc!.dueDate!) : widget.due ?? DateTime.now().add(Duration(days: widget.kind == 'QUOTE' ? 15 : 30));
  late final _notes = TextEditingController(text: _src?.notes ?? '');
  late final _terms = TextEditingController(text: _src?.terms ?? '');
  late final List<_ItemCtl> _items;
  Issuer? _issuer;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _clientId = _src?.clientId;
    final biz = ref.read(businessProvider).value;
    _issuer = biz?.issuer;
    _terms.text = _src?.terms ?? _issuer?.defaultTerms ?? '';
    _items = [for (final i in (_src?.items ?? [DocItem(taxPct: _issuer?.defaultTaxPct ?? '0')])) _ItemCtl(i)];
  }

  @override
  void dispose() {
    for (final i in _items) {
      i.dispose();
    }
    _clientName.dispose();
    _notes.dispose();
    _terms.dispose();
    super.dispose();
  }

  List<DocItem> get _filled => [for (final c in _items) if (c.item.filled) c.item];

  Future<void> _save() async {
    final biz = ref.read(businessProvider).value;
    final client = biz?.clients.where((c) => c.id == _clientId).firstOrNull;
    final name = client?.name ?? _clientName.text.trim();
    if (name.isEmpty) return setState(() => _error = 'Elige un cliente o escribe su nombre.');
    if (_filled.isEmpty) return setState(() => _error = 'Agrega al menos una línea con descripción y precio.');
    setState(() {
      _busy = true;
      _error = null;
    });
    final me = _issuer;
    try {
      await ref.read(repositoryProvider)!.saveDocument(
            existing: widget.doc,
            kind: widget.kind,
            clientId: _clientId,
            issueDate: todayIso(_issue),
            dueDate: _due == null ? null : todayIso(_due!),
            currency: _currency,
            payload: docPayload(
              issuer: Party(name: me?.name ?? '', taxId: me?.taxId ?? '', email: me?.email ?? '', phone: me?.phone ?? '', address: me?.address ?? ''),
              client: Party(name: name, taxId: client?.taxId ?? '', email: client?.email ?? '', phone: client?.phone ?? '', address: client?.address ?? ''),
              items: _filled,
              notes: _notes.text.trim(),
              terms: _terms.text.trim(),
            ),
          );
      ref.invalidate(businessProvider);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = businessError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final biz = ref.watch(businessProvider).value;
    final money = ref.watch(moneyProvider);
    final currencies = ref.watch(currenciesProvider).value?.keys.toList() ?? [_currency];
    final totals = documentTotals(_filled);
    final t = Theme.of(context).textTheme;
    final quote = widget.kind == 'QUOTE';
    return Scaffold(
      appBar: AppBar(title: Text(widget.doc != null ? (quote ? 'Editar cotización' : 'Editar documento de cobro') : (quote ? 'Nueva cotización' : 'Nuevo documento de cobro'))),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 40), children: [
          DropdownButtonFormField<String?>(
            initialValue: biz?.clients.any((c) => c.id == _clientId) == true ? _clientId : null,
            decoration: const InputDecoration(labelText: 'Cliente'),
            items: [const DropdownMenuItem(value: null, child: Text('Sin cliente guardado')), for (final c in biz?.clients ?? const <Client>[]) DropdownMenuItem(value: c.id, child: Text(c.name))],
            onChanged: (v) => setState(() {
              _clientId = v;
              final c = biz?.clients.where((x) => x.id == v).firstOrNull;
              if (c != null) _clientName.text = c.name;
            }),
          ),
          if (_clientId == null) ...[gap(), TextField(controller: _clientName, decoration: const InputDecoration(labelText: 'Nombre del cliente'), textCapitalization: TextCapitalization.words)],
          gap(),
          DropdownButtonFormField<String>(initialValue: _currency, decoration: const InputDecoration(labelText: 'Moneda'), items: [for (final c in currencies) DropdownMenuItem(value: c, child: Text(c))], onChanged: (v) => setState(() => _currency = v ?? _currency)),
          DateField(label: 'Fecha', value: _issue, onChanged: (v) => setState(() => _issue = v ?? _issue)),
          DateField(label: quote ? 'Válida hasta' : 'Vence', value: _due, clearable: true, onChanged: (v) => setState(() => _due = v)),
          gap(8),
          Text('Líneas', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
          gap(8),
          for (var i = 0; i < _items.length; i++)
            Container(
              margin: const EdgeInsets.only(bottom: 12),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(border: Border.all(color: Theme.of(context).colorScheme.outlineVariant), borderRadius: BorderRadius.circular(14)),
              child: Column(children: [
                Row(children: [
                  Expanded(child: TextField(controller: _items[i].description, decoration: const InputDecoration(labelText: 'Descripción'), onChanged: (_) => setState(() {}))),
                  IconButton(tooltip: 'Quitar línea', onPressed: _items.length == 1 ? null : () => setState(() => _items.removeAt(i).dispose()), icon: const Icon(Icons.delete_outline)),
                ]),
                gap(8),
                Row(children: [
                  Expanded(child: _pct(_items[i].quantity, 'Cantidad')),
                  const SizedBox(width: 8),
                  Expanded(flex: 2, child: _pct(_items[i].unitPrice, 'Precio')),
                ]),
                gap(8),
                Row(children: [
                  Expanded(child: _pct(_items[i].discount, 'Desc. %')),
                  const SizedBox(width: 8),
                  Expanded(child: _pct(_items[i].tax, 'Imp. %')),
                ]),
              ]),
            ),
          OutlinedButton.icon(onPressed: () => setState(() => _items.add(_ItemCtl(DocItem(taxPct: _issuer?.defaultTaxPct ?? '0')))), icon: const Icon(Icons.add), label: const Text('Agregar línea')),
          gap(16),
          Align(
            alignment: Alignment.centerRight,
            child: Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('Subtotal: ${money(totals.subtotal, _currency)}'),
              if (totals.discount != '0.00') Text('Descuento: -${money(totals.discount, _currency)}'),
              Text('Impuestos: ${money(totals.tax, _currency)}'),
              Text('Total: ${money(totals.total, _currency)}', style: t.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            ]),
          ),
          gap(16),
          TextField(controller: _notes, decoration: const InputDecoration(labelText: 'Notas'), maxLines: 2),
          gap(),
          TextField(controller: _terms, decoration: const InputDecoration(labelText: 'Condiciones'), maxLines: 2),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
          gap(16),
          FilledButton(onPressed: _busy ? null : _save, child: _busy ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : const Text('Guardar borrador')),
        ]),
      ),
    );
  }

  Widget _pct(TextEditingController c, String label) => TextField(controller: c, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: label), onChanged: (_) => setState(() {}));
}
