import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/ai/usage.dart';
import '../../state/ai.dart';
import '../../ui/widgets.dart';

String tokens(int n) => NumberFormat('#,##0', 'en_US').format(n);

String messagesLabel(int n) => n == 1 ? '1 mensaje' : '$n mensajes';

const _toolLabels = {
  'get_overview': 'resumen de cuentas',
  'search_transactions': 'buscar movimientos',
  'summarize_transactions': 'totales de movimientos',
  'get_budgets': 'presupuestos',
  'get_debts': 'deudas',
  'get_savings_and_investments': 'ahorro e inversiones',
  'get_recurring': 'recurrentes',
  'propose_movement': 'proponer movimiento',
  'propose_debt': 'proponer deuda',
  'propose_transfer': 'proponer transferencia',
  'propose_debt_payment': 'proponer abono',
  'get_business': 'documentos de negocio',
  'propose_document': 'proponer documento',
};

/// En qué se van los tokens: totales y detalle de cada pregunta.
class AiUsageScreen extends ConsumerWidget {
  const AiUsageScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entries = ref.watch(aiUsageProvider).value ?? const <AiUsageEntry>[];
    final t = Theme.of(context).textTheme;
    final input = entries.fold(0, (s, e) => s + e.input);
    final output = entries.fold(0, (s, e) => s + e.output);
    final cached = entries.fold(0, (s, e) => s + e.cached);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Consumo de la IA'),
        actions: [
          if (entries.isNotEmpty)
            IconButton(
              tooltip: 'Borrar historial',
              icon: const Icon(Icons.delete_outline),
              onPressed: () async {
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (c) => AlertDialog(
                    title: const Text('Borrar historial'),
                    content: const Text('Se borra el registro de consumo de este teléfono. Lo que ya gastaste lo sigue mostrando tu proveedor.'),
                    actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')), TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Borrar'))],
                  ),
                );
                if (ok == true) await ref.read(aiUsageProvider.notifier).clear();
              },
            ),
        ],
      ),
      body: SafeArea(
        child: entries.isEmpty
            ? const Center(child: Padding(padding: EdgeInsets.all(28), child: EmptyBox('Todavía no hay preguntas registradas.')))
            : ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  SoftCard(
                    padding: const EdgeInsets.all(16),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(messagesLabel(entries.length), style: t.titleMedium),
                      const SizedBox(height: 6),
                      Text('Entrada: ${tokens(input)} tokens', style: t.bodyLarge),
                      Text('Salida: ${tokens(output)} tokens', style: t.bodyLarge),
                      if (cached > 0) Text('De la entrada, ${tokens(cached)} salieron de la caché (más baratos).', style: t.bodySmall),
                    ]),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'La entrada incluye las instrucciones, la conversación anterior y los datos consultados, y se vuelve a enviar en cada paso. «Nueva conversación» la reduce.',
                    style: t.bodySmall,
                  ),
                  const SizedBox(height: 8),
                  for (final e in entries)
                    ExpansionTile(
                      key: ValueKey(e.at),
                      tilePadding: EdgeInsets.zero,
                      title: Text(e.question, maxLines: 2, overflow: TextOverflow.ellipsis),
                      subtitle: Text(
                        '${_when(e.at)} · ${e.model}${e.photo ? ' · con foto' : ''}${e.failed ? ' · falló' : ''}\nEntrada ${tokens(e.input)} · Salida ${tokens(e.output)}',
                        style: t.bodySmall,
                      ),
                      expandedCrossAxisAlignment: CrossAxisAlignment.start,
                      childrenPadding: const EdgeInsets.only(bottom: 12),
                      children: [
                        for (final (i, r) in e.rounds.indexed)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Text(
                              'Paso ${i + 1}: entrada ${tokens(r.input)}, salida ${tokens(r.output)} · ${r.tools.isEmpty ? 'respuesta' : 'consultó ${r.tools.map((n) => _toolLabels[n] ?? n).join(', ')}'}',
                              style: t.bodyMedium,
                            ),
                          ),
                      ],
                    ),
                ],
              ),
      ),
    );
  }

  static String _when(String iso) {
    final d = DateTime.tryParse(iso);
    return d == null ? '' : DateFormat('d MMM, HH:mm', 'es').format(d);
  }
}
