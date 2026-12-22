import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../data/receipts.dart';
import '../../state/session.dart';
import '../../ui/widgets.dart';
import '../transactions/add_transaction_sheet.dart';

final receiptsRepoProvider = Provider<ReceiptsRepository?>((ref) {
  final me = ref.watch(sessionProvider).me;
  if (me == null) return null;
  return ReceiptsRepository(ref.read(apiClientProvider), ref.read(vaultProvider), me.user.id);
});

final receiptsProvider = FutureProvider<List<Receipt>>((ref) async => await ref.watch(receiptsRepoProvider)?.load() ?? const []);
final whatsappProvider = FutureProvider<WhatsappStatus?>((ref) async {
  try {
    return await ref.watch(receiptsRepoProvider)?.status();
  } on ApiException {
    return null;
  }
});

const _categoryNames = {
  'groceries': 'Supermercado', 'restaurants': 'Restaurantes', 'transport': 'Transporte', 'fuel': 'Combustible', 'utilities': 'Servicios', 'rent': 'Alquiler', 'health': 'Salud', 'education': 'Educación',
  'entertainment': 'Entretenimiento', 'subscriptions': 'Suscripciones', 'shopping': 'Compras', 'travel': 'Viajes', 'insurance': 'Seguros', 'taxes': 'Impuestos', 'debt_payment': 'Pago de deuda', 'other': 'Otros',
};

/// Bandeja de comprobantes: fotos o PDFs que la IA ya leyó (subidos acá o enviados por WhatsApp).
class ReceiptsScreen extends ConsumerWidget {
  const ReceiptsScreen({super.key});

  Future<void> _upload(BuildContext context, WidgetRef ref, ImageSource source) async {
    final repo = ref.read(receiptsRepoProvider)!;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final f = await ImagePicker().pickImage(source: source, maxWidth: 2200, maxHeight: 2200, imageQuality: 85);
      if (f == null) return;
      messenger.showSnackBar(const SnackBar(content: Text('Leyendo el comprobante…')));
      await repo.upload(f.name, await f.readAsBytes());
      ref.invalidate(receiptsProvider);
      ref.invalidate(whatsappProvider);
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('No se pudo subir: $e')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final receipts = ref.watch(receiptsProvider);
    final wa = ref.watch(whatsappProvider).value;
    return ScreenScaffold(
      title: 'Comprobantes',
      onRefresh: () async {
        ref.invalidate(receiptsProvider);
        ref.invalidate(whatsappProvider);
      },
      floating: FloatingActionButton.extended(
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          builder: (c) => SafeArea(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Tomar foto'), onTap: () { Navigator.pop(c); _upload(context, ref, ImageSource.camera); }),
              ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Elegir de la galería'), onTap: () { Navigator.pop(c); _upload(context, ref, ImageSource.gallery); }),
            ]),
          ),
        ),
        icon: const Icon(Icons.add_a_photo_outlined),
        label: const Text('Comprobante'),
      ),
      children: [
        if (wa != null) _WhatsappCard(wa),
        const SectionHeader('Por revisar'),
        receipts.view(
          retry: () => ref.invalidate(receiptsProvider),
          data: (list) => Column(children: [
            if (list.isEmpty) const EmptyBox('No tienes comprobantes pendientes.\nSube una foto o envíala por WhatsApp.'),
            for (final r in list)
              EntryRow(
                title: r.merchant ?? 'Comprobante',
                subtitle: '${_categoryNames[r.category] ?? r.category} · ${r.date ?? r.createdAt.substring(0, 10)}',
                amount: r.total == null ? '' : '${r.currency ?? ''} ${r.total}'.trim(),
                color: const Color(0xFF4F46E5),
                icon: Icons.receipt_long_outlined,
                onTap: () => showModalBottomSheet<void>(context: context, isScrollControlled: true, builder: (_) => _ReceiptSheet(r)),
              ),
          ]),
        ),
      ],
    );
  }
}

class _WhatsappCard extends ConsumerWidget {
  const _WhatsappCard(this.s);
  final WhatsappStatus s;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(receiptsRepoProvider)!;
    return SoftCard(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text('WhatsApp', style: Theme.of(context).textTheme.titleMedium),
        const SizedBox(height: 6),
        if (!s.configured) const Text('El envío por WhatsApp no está disponible en este servidor. Aún puedes subir fotos desde la app.')
        else if (s.linked) ...[
          Text('Vinculado. Envía tus comprobantes al ${s.number ?? 'número de Commit'}.${s.monthlyLimit > 0 ? ' Usados este mes: ${s.usedThisMonth}/${s.monthlyLimit}.' : ''}'),
          TextButton(onPressed: () async { await repo.unlink(); ref.invalidate(whatsappProvider); }, child: const Text('Desvincular')),
        ] else ...[
          Text(s.subscriptionRequired && !s.subscriptionActive ? 'Necesitas una suscripción activa (se contrata desde la web de Commit).' : 'Vincula tu WhatsApp para enviar comprobantes y verlos aquí.'),
          if (!s.subscriptionRequired || s.subscriptionActive)
            TextButton(
              onPressed: () async {
                final r = await repo.linkCode();
                if (!context.mounted) return;
                await showDialog<void>(
                  context: context,
                  builder: (d) => AlertDialog(
                    title: const Text('Código de vinculación'),
                    content: Text('Envía este código por WhatsApp al ${s.number ?? 'número de Commit'}:\n\n${r.code}\n\nCaduca en unos minutos.'),
                    actions: [
                      TextButton(onPressed: () => Clipboard.setData(ClipboardData(text: r.code)), child: const Text('Copiar')),
                      TextButton(onPressed: () => Navigator.pop(d), child: const Text('Listo')),
                    ],
                  ),
                );
                ref.invalidate(whatsappProvider);
              },
              child: const Text('Vincular WhatsApp'),
            ),
        ],
      ]),
    );
  }
}

class _ReceiptSheet extends ConsumerWidget {
  const _ReceiptSheet(this.r);
  final Receipt r;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.read(receiptsRepoProvider)!;
    final isBill = r.documentType == 'card_statement' || r.documentType == 'bill' || r.documentType == 'loan_payment';
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(r.merchant ?? 'Comprobante', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 8),
          Text('Total: ${r.total ?? '—'} ${r.currency ?? ''}'),
          Text('Fecha: ${r.date ?? '—'}'),
          Text('Categoría sugerida: ${_categoryNames[r.category] ?? r.category}'),
          if (r.paymentMethod != null) Text('Pago: ${r.paymentMethod}${r.cardLast4 != null ? ' ····${r.cardLast4}' : ''}'),
          if (r.statementDue != null) Text('Total a pagar del estado de cuenta: ${r.statementDue}'),
          for (final i in r.items.take(8)) Text('· ${i.description}${i.amount != null ? '  ${i.amount}' : ''}', style: Theme.of(context).textTheme.bodySmall),
          if (r.confidence < 0.6) const Padding(padding: EdgeInsets.only(top: 8), child: Text('La lectura tiene poca confianza: revisa los datos.', style: TextStyle(fontStyle: FontStyle.italic))),
          if (r.notes != null) Text(r.notes!, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 16),
          Row(children: [
            Expanded(
              child: FilledButton(
                onPressed: () async {
                  Navigator.pop(context);
                  await showAddTransaction(context, prefill: (amount: r.total, description: r.merchant, date: r.date));
                  if (!context.mounted) return;
                  final remove = await showDialog<bool>(
                    context: context,
                    builder: (d) => AlertDialog(title: const Text('¿Quitar de la bandeja?'), content: const Text('Si ya lo registraste, puedes quitar este comprobante.'), actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Dejar')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Quitar'))]),
                  );
                  if (remove == true) {
                    await repo.remove(r.id);
                    ref.invalidate(receiptsProvider);
                  }
                },
                child: Text(isBill ? 'Registrar pago' : 'Registrar gasto'),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: () async {
                Navigator.pop(context);
                await repo.remove(r.id);
                ref.invalidate(receiptsProvider);
              },
              child: const Text('Descartar'),
            ),
          ]),
        ]),
      ),
    );
  }
}
