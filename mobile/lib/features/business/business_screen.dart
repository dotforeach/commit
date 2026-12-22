import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/api/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../data/business.dart';
import '../../data/business_pdf.dart';
import '../../data/models.dart';
import '../../data/period.dart';
import '../../state/data.dart';
import '../../ui/form_sheet.dart';
import '../../ui/widgets.dart';
import 'document_editor.dart';

const _notFiscal = 'Son documentos comerciales: no son facturas fiscales ni reemplazan la facturación electrónica de la DGI.';

const _statusLabels = {'DRAFT': 'Borrador', 'SENT': 'Emitido', 'ACCEPTED': 'Aceptada', 'REJECTED': 'Rechazada', 'PAID': 'Pagado', 'VOID': 'Anulado'};

/// Mensaje legible para un error al guardar (el plan se valida en el servidor).
String businessError(Object e) {
  if (e is ApiException) {
    if (e.statusCode == 403) return 'Necesitas el plan Emprendedor vigente para esto.';
    if (e.statusCode == 409) return 'Cambió mientras lo editabas; actualiza e intenta de nuevo.';
    return e.message;
  }
  return 'No se pudo guardar: $e';
}

class BusinessScreen extends ConsumerStatefulWidget {
  const BusinessScreen({super.key});
  @override
  ConsumerState<BusinessScreen> createState() => _BusinessScreenState();
}

class _BusinessScreenState extends ConsumerState<BusinessScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final biz = ref.watch(businessProvider);
    final canWrite = ref.watch(repositoryProvider)?.household.canWrite ?? false;
    final t = Theme.of(context).textTheme;
    return ScreenScaffold(
      title: 'Negocio',
      onRefresh: () async {
        ref.invalidate(businessProvider);
        await ref.read(businessProvider.future);
      },
      children: [
        biz.view(
          retry: () => ref.invalidate(businessProvider),
          data: (b) {
            final editable = canWrite && b.entitled;
            if (!b.enabled) {
              return SoftCard(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Activa Negocio', style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
                  gap(8),
                  const Text('Crea cotizaciones y documentos de cobro con tus datos, lleva tus clientes y registra los cobros como ingresos en Commit. Todo cifrado.'),
                  if (!b.entitled) ...[gap(), const _Notice('Negocio es parte del plan Emprendedor. Puedes preparar tu perfil, pero necesitas el plan vigente para crear documentos.')],
                  gap(),
                  Text(_notFiscal, style: t.bodySmall),
                  gap(16),
                  FilledButton(onPressed: canWrite ? () => showIssuerForm(context, null) : null, child: const Text('Crear el perfil de mi negocio')),
                ]),
              );
            }
            return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (!b.entitled) const _Notice('Tu plan Emprendedor no está vigente: puedes ver tus documentos, pero no crear ni cambiar nada.'),
              Text(_notFiscal, style: t.bodySmall),
              gap(),
              SegmentedButton<int>(
                segments: const [ButtonSegment(value: 0, label: Text('Documentos')), ButtonSegment(value: 1, label: Text('Clientes')), ButtonSegment(value: 2, label: Text('Mi negocio'))],
                selected: {_tab},
                onSelectionChanged: (s) => setState(() => _tab = s.first),
                showSelectedIcon: false,
              ),
              gap(16),
              switch (_tab) {
                0 => _Documents(b, editable: editable),
                1 => _Clients(b, editable: editable),
                _ => _Me(b, editable: editable),
              },
            ]);
          },
        ),
      ],
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: Theme.of(context).colorScheme.tertiaryContainer, borderRadius: BorderRadius.circular(12)),
        child: Text(text, style: TextStyle(color: Theme.of(context).colorScheme.onTertiaryContainer)),
      );
}

// ── Documentos ──

class _Documents extends ConsumerWidget {
  const _Documents(this.b, {required this.editable});
  final Business b;
  final bool editable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final money = ref.watch(moneyProvider);
    final t = Theme.of(context).textTheme;
    final month = todayIso().substring(0, 7);
    String sum(Iterable<BizDoc> docs) {
      final by = <String, double>{};
      for (final d in docs) {
        by[d.currency] = (by[d.currency] ?? 0) + (double.tryParse(d.totals.total) ?? 0);
      }
      return by.isEmpty ? '—' : by.entries.map((e) => money(e.value.toStringAsFixed(2), e.key)).join(' · ');
    }

    final invoices = b.documents.where((d) => !d.isQuote);
    // Más reciente primero: por fecha y, a igual fecha, el creado después.
    final docs = [for (var i = 0; i < b.documents.length; i++) (i, b.documents[i])]..sort((x, y) {
        final c = y.$2.issueDate.compareTo(x.$2.issueDate);
        return c != 0 ? c : y.$1.compareTo(x.$1);
      });
    Widget kpi(String label, String value) => Expanded(
          child: SoftCard(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label, style: t.bodySmall), gap(4), Text(value, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w700))])),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        kpi('Por cobrar', sum(invoices.where((d) => d.status == 'SENT'))),
        const SizedBox(width: 10),
        kpi('Cobrado este mes', sum(invoices.where((d) => d.status == 'PAID' && (d.paidAt ?? d.issueDate).startsWith(month)))),
      ]),
      if (editable) ...[
        gap(16),
        Row(children: [
          Expanded(child: FilledButton.icon(onPressed: () => openEditor(context, kind: 'INVOICE'), icon: const Icon(Icons.receipt_long_outlined), label: const Text('Documento de cobro'))),
          const SizedBox(width: 10),
          Expanded(child: OutlinedButton.icon(onPressed: () => openEditor(context, kind: 'QUOTE'), icon: const Icon(Icons.request_quote_outlined), label: const Text('Cotización'))),
        ]),
      ],
      gap(16),
      if (docs.isEmpty) const EmptyBox('Todavía no hay documentos.'),
      for (final (_, d) in docs)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SoftCard(
            onTap: () => _actions(context, ref, d),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(d.title, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
                  Text('${d.client.name} · ${d.issueDate}', style: t.bodySmall),
                  gap(4),
                  Text(_statusLabels[d.status] ?? d.status, style: t.labelMedium?.copyWith(color: d.status == 'PAID' || d.status == 'ACCEPTED' ? Brand.income : d.status == 'VOID' || d.status == 'REJECTED' ? Brand.expense : null, fontWeight: FontWeight.w600)),
                ]),
              ),
              Text(money(d.totals.total, d.currency), style: t.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
    ]);
  }

  Future<void> _share(BuildContext context, WidgetRef ref, BizDoc d) async {
    final money = ref.read(moneyProvider);
    final messenger = ScaffoldMessenger.of(context);
    final style = await _pickStyle(context);
    if (style == null) return;
    try {
      final bytes = await businessPdf(d, (a) => money(a, d.currency), template: style.template, palette: style.palette);
      final dir = await getTemporaryDirectory();
      final name = '${d.kindLabel.toLowerCase().replaceAll(' ', '-')}-${d.number == null ? 'borrador' : docNumber(d.number)}.pdf';
      final file = File('${dir.path}/$name');
      await file.writeAsBytes(bytes, flush: true);
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: 'application/pdf')], subject: d.title));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('No se pudo generar el PDF: $e')));
    }
  }

  /// Pregunta color y plantilla, marcando los de "Mi negocio". Devuelve null si se cierra la hoja.
  Future<({PdfTemplate template, PdfPalette palette})?> _pickStyle(BuildContext context) {
    final current = PdfTemplate.byName(b.issuer?.template);
    var palette = PdfPalette.byName(b.issuer?.palette);
    return showModalBottomSheet<({PdfTemplate template, PdfPalette palette})>(
      context: context,
      isScrollControlled: true,
      builder: (c) => StatefulBuilder(
        builder: (c, setSheet) => SafeArea(
          child: SingleChildScrollView(
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.fromLTRB(24, 16, 24, 8), child: Text('Colores', style: Theme.of(c).textTheme.titleMedium)),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Wrap(spacing: 8, runSpacing: 4, children: [
                  for (final option in PdfPalette.values)
                    ChoiceChip(
                      avatar: CircleAvatar(backgroundColor: Color(option.argb)),
                      label: Text(option.label),
                      showCheckmark: false,
                      selected: option == palette,
                      onSelected: (_) => setSheet(() => palette = option),
                    ),
                ]),
              ),
              Padding(padding: const EdgeInsets.fromLTRB(24, 16, 24, 4), child: Text('Elige la plantilla', style: Theme.of(c).textTheme.titleMedium)),
              for (final option in PdfTemplate.values)
                ListTile(
                  leading: Icon(Icons.description_outlined, color: Color(palette.argb)),
                  title: Text(option.label),
                  subtitle: Text(option.description),
                  trailing: option == current ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.pop(c, (template: option, palette: palette)),
                ),
            ]),
          ),
        ),
      ),
    );
  }

  Future<void> _run(BuildContext context, WidgetRef ref, Future<void> Function() action) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      ref.invalidate(businessProvider);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(businessError(e))));
    }
  }

  Future<bool> _confirm(BuildContext context, String title, String body, String action) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(title: Text(title), content: Text(body), actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')), TextButton(onPressed: () => Navigator.pop(c, true), child: Text(action))]),
      ) ==
      true;

  void _actions(BuildContext context, WidgetRef ref, BizDoc d) {
    final repo = ref.read(repositoryProvider)!;
    Widget item(IconData icon, String label, Future<void> Function() onTap) => ListTile(
          leading: Icon(icon),
          title: Text(label),
          onTap: () async {
            Navigator.pop(context);
            await onTap();
          },
        );
    showModalBottomSheet<void>(
      context: context,
      builder: (c) => SafeArea(
        child: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(padding: const EdgeInsets.fromLTRB(24, 8, 24, 8), child: Align(alignment: Alignment.centerLeft, child: Text(d.title, style: Theme.of(context).textTheme.titleMedium))),
            item(Icons.picture_as_pdf_outlined, 'Ver y compartir PDF', () => _share(context, ref, d)),
            if (editable) ...[
              if (d.isDraft) ...[
                item(Icons.edit_outlined, 'Editar', () async => openEditor(context, kind: d.kind, doc: d)),
                item(Icons.task_alt, 'Emitir', () async {
                  if (await _confirm(context, '¿Emitir este documento?', 'Recibirá su número consecutivo y ya no se podrá editar ni borrar: solo anular.', 'Emitir') && context.mounted) {
                    await _run(context, ref, () => repo.setDocStatus(d, 'SENT'));
                  }
                }),
                item(Icons.delete_outline, 'Borrar borrador', () async {
                  if (await _confirm(context, '¿Borrar el borrador?', 'Los borradores se pueden borrar; lo emitido se anula.', 'Borrar') && context.mounted) {
                    await _run(context, ref, () => repo.removeDraft(d));
                  }
                }),
              ],
              if (d.isQuote && d.status == 'SENT') ...[
                item(Icons.check_circle_outline, 'Marcar aceptada', () => _run(context, ref, () => repo.setDocStatus(d, 'ACCEPTED'))),
                item(Icons.cancel_outlined, 'Marcar rechazada', () => _run(context, ref, () => repo.setDocStatus(d, 'REJECTED'))),
              ],
              if (d.isQuote && d.status == 'ACCEPTED') item(Icons.receipt_long_outlined, 'Crear documento de cobro', () async => openEditor(context, kind: 'INVOICE', from: d)),
              if (!d.isQuote && d.status == 'SENT') item(Icons.payments_outlined, 'Marcar pagado', () async => showFormSheet(context, PaySheet(doc: d))),
              if (!d.isQuote && d.status == 'PAID') item(Icons.undo, 'Deshacer el pago', () => _run(context, ref, () => repo.setDocStatus(d, 'SENT', payload: d.payload(clearPaid: true)))),
              if (const {'SENT', 'ACCEPTED', 'REJECTED'}.contains(d.status))
                item(Icons.block, 'Anular', () async {
                  if (await _confirm(context, '¿Anular este documento?', 'Queda registrado como anulado y conserva su número. Si hay que corregir algo, crea otro.', 'Anular') && context.mounted) {
                    await _run(context, ref, () => repo.setDocStatus(d, 'VOID'));
                  }
                }),
            ],
          ]),
        ),
      ),
    );
  }
}

// ── Cobro ──

/// Marcar un documento de cobro como pagado, y registrar el ingreso en una cuenta de la misma moneda.
class PaySheet extends ConsumerStatefulWidget {
  const PaySheet({super.key, required this.doc});
  final BizDoc doc;
  @override
  ConsumerState<PaySheet> createState() => _PaySheetState();
}

class _PaySheetState extends ConsumerState<PaySheet> {
  DateTime _date = DateTime.now();
  String? _accountId;

  @override
  Widget build(BuildContext context) {
    final d = widget.doc;
    final money = ref.watch(moneyProvider);
    final accounts = ref.watch(accountsProvider).value ?? const <Account>[];
    final eligible = [for (final a in accounts) if (a.currency == d.currency && !a.archived && a.type != AccountType.creditCard) a];
    return FormSheet(
      title: 'Marcar como pagado',
      saveLabel: 'Marcar pagado',
      onSave: () async {
        final repo = ref.read(repositoryProvider)!;
        try {
          if (_accountId != null) {
            await repo.createTransaction(type: TxType.income, accountId: _accountId!, categoryId: null, date: todayIso(_date), amount: d.totals.total, description: '${d.client.name} · ${docNumber(d.number)}');
          }
          await repo.setDocStatus(d, 'PAID', payload: d.payload(paidAtOverride: todayIso(_date)));
        } catch (e) {
          return businessError(e);
        }
        ref.invalidate(businessProvider);
        ref.invalidate(transactionsProvider);
        return null;
      },
      children: [
        Text('Cobro de ${money(d.totals.total, d.currency)}.'),
        gap(),
        DateField(label: 'Fecha del cobro', value: _date, onChanged: (v) => setState(() => _date = v ?? _date)),
        gap(),
        DropdownButtonFormField<String?>(
          initialValue: _accountId,
          decoration: const InputDecoration(labelText: 'Registrar el ingreso en', helperText: 'Solo cuentas en la misma moneda del documento.'),
          items: [const DropdownMenuItem(value: null, child: Text('No registrar ingreso')), for (final a in eligible) DropdownMenuItem(value: a.id, child: Text(a.name))],
          onChanged: (v) => setState(() => _accountId = v),
        ),
      ],
    );
  }
}

// ── Clientes y perfil ──

class _Clients extends ConsumerWidget {
  const _Clients(this.b, {required this.editable});
  final Business b;
  final bool editable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      if (editable) FilledButton.icon(onPressed: () => showPartyForm(context, null), icon: const Icon(Icons.add), label: const Text('Nuevo cliente')),
      gap(12),
      if (b.clients.isEmpty) const EmptyBox('Aún no tienes clientes.'),
      for (final c in b.clients)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SoftCard(
            onTap: editable ? () => showPartyForm(context, c) : null,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(c.name, style: t.titleSmall?.copyWith(fontWeight: FontWeight.w600)),
              Text([c.taxId, c.email, c.phone].where((x) => x.isNotEmpty).join('  ·  '), style: t.bodySmall),
            ]),
          ),
        ),
    ]);
  }
}

class _Me extends StatelessWidget {
  const _Me(this.b, {required this.editable});
  final Business b;
  final bool editable;

  @override
  Widget build(BuildContext context) {
    final me = b.issuer!;
    final t = Theme.of(context).textTheme;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      SoftCard(
        onTap: editable ? () => showIssuerForm(context, me) : null,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(me.name, style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
          if (me.taxId.isNotEmpty) Text('RUC / cédula: ${me.taxId}', style: t.bodySmall),
          gap(8),
          Text([me.address, [me.phone, me.email].where((x) => x.isNotEmpty).join('  ')].where((x) => x.isNotEmpty).join('\n'), style: t.bodySmall),
          gap(8),
          Text('Impuesto por defecto: ${me.defaultTaxPct} %', style: t.bodyMedium),
          if (me.defaultTerms.isNotEmpty) Text(me.defaultTerms, style: t.bodySmall),
        ]),
      ),
      gap(12),
      Text('Tus clientes, precios y documentos se cifran en tu dispositivo; el servidor no puede leerlos.', style: t.bodySmall),
    ]);
  }
}

Future<void> showIssuerForm(BuildContext context, Issuer? existing) => showFormSheet(context, _PartyForm(issuer: true, existingIssuer: existing));
Future<void> showPartyForm(BuildContext context, Client? existing) => showFormSheet(context, _PartyForm(issuer: false, existingClient: existing));

class _PartyForm extends ConsumerStatefulWidget {
  const _PartyForm({required this.issuer, this.existingIssuer, this.existingClient});
  final bool issuer;
  final Issuer? existingIssuer;
  final Client? existingClient;
  @override
  ConsumerState<_PartyForm> createState() => _PartyFormState();
}

class _PartyFormState extends ConsumerState<_PartyForm> {
  late final Party _p = widget.existingIssuer ?? widget.existingClient ?? const Party();
  late final _name = TextEditingController(text: _p.name);
  late final _taxId = TextEditingController(text: _p.taxId);
  late final _email = TextEditingController(text: _p.email);
  late final _phone = TextEditingController(text: _p.phone);
  late final _address = TextEditingController(text: _p.address);
  late final _notes = TextEditingController(text: _p.notes);
  late final _tax = TextEditingController(text: widget.existingIssuer?.defaultTaxPct ?? '7');
  late final _terms = TextEditingController(text: widget.existingIssuer?.defaultTerms ?? '');

  late PdfTemplate _template = PdfTemplate.byName(widget.existingIssuer?.template);
  late PdfPalette _palette = PdfPalette.byName(widget.existingIssuer?.palette);

  @override
  Widget build(BuildContext context) {
    return FormSheet(
      title: widget.issuer ? 'Mi negocio' : (widget.existingClient == null ? 'Nuevo cliente' : 'Editar cliente'),
      onSave: () async {
        final name = _name.text.trim();
        if (name.isEmpty) return 'Escribe el nombre o la razón social.';
        final repo = ref.read(repositoryProvider)!;
        try {
          if (widget.issuer) {
            await repo.saveIssuer(
              widget.existingIssuer,
              Issuer(id: widget.existingIssuer?.id ?? '', revision: widget.existingIssuer?.revision ?? '0', name: name, taxId: _taxId.text.trim(), email: _email.text.trim(), phone: _phone.text.trim(), address: _address.text.trim(), defaultTaxPct: _tax.text.trim().isEmpty ? '0' : _tax.text.trim(), defaultTerms: _terms.text.trim(), template: _template.name, palette: _palette.name),
            );
          } else {
            await repo.saveClient(widget.existingClient, Party(name: name, taxId: _taxId.text.trim(), email: _email.text.trim(), phone: _phone.text.trim(), address: _address.text.trim(), notes: _notes.text.trim()));
          }
        } catch (e) {
          return businessError(e);
        }
        ref.invalidate(businessProvider);
        return null;
      },
      onDelete: widget.existingClient == null
          ? null
          : () async {
              await ref.read(repositoryProvider)!.removeClient(widget.existingClient!);
              ref.invalidate(businessProvider);
            },
      deleteLabel: 'Borrar cliente',
      deleteConfirm: 'Sus documentos se conservan con el nombre que tenían.',
      children: [
        TextField(controller: _name, decoration: const InputDecoration(labelText: 'Nombre o razón social'), textCapitalization: TextCapitalization.words),
        gap(),
        TextField(controller: _taxId, decoration: const InputDecoration(labelText: 'RUC / cédula')),
        gap(),
        TextField(controller: _email, decoration: const InputDecoration(labelText: 'Correo'), keyboardType: TextInputType.emailAddress),
        gap(),
        TextField(controller: _phone, decoration: const InputDecoration(labelText: 'Teléfono'), keyboardType: TextInputType.phone),
        gap(),
        TextField(controller: _address, decoration: const InputDecoration(labelText: 'Dirección'), maxLines: 2),
        gap(),
        if (widget.issuer) ...[
          TextField(controller: _tax, decoration: const InputDecoration(labelText: 'Impuesto por defecto (ITBMS)', suffixText: '%', helperText: 'Se propone en cada línea; puedes cambiarlo.'), keyboardType: const TextInputType.numberWithOptions(decimal: true)),
          gap(),
          TextField(controller: _terms, decoration: const InputDecoration(labelText: 'Condiciones y forma de pago', helperText: 'Sale al pie de tus documentos.'), maxLines: 3),
          gap(),
          DropdownButtonFormField<PdfTemplate>(
            initialValue: _template,
            decoration: const InputDecoration(labelText: 'Plantilla de documentos', helperText: 'La misma en la web y en la app.'),
            items: [for (final option in PdfTemplate.values) DropdownMenuItem(value: option, child: Text(option.label))],
            onChanged: (v) => _template = v ?? _template,
          ),
          gap(),
          DropdownButtonFormField<PdfPalette>(
            initialValue: _palette,
            decoration: const InputDecoration(labelText: 'Colores de documentos'),
            items: [
              for (final option in PdfPalette.values)
                DropdownMenuItem(value: option, child: Row(mainAxisSize: MainAxisSize.min, children: [CircleAvatar(radius: 8, backgroundColor: Color(option.argb)), const SizedBox(width: 10), Text(option.label)])),
            ],
            onChanged: (v) => _palette = v ?? _palette,
          ),
        ] else
          TextField(controller: _notes, decoration: const InputDecoration(labelText: 'Notas'), maxLines: 2),
      ],
    );
  }
}
