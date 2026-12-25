import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/ai/history.dart';
import '../../state/ai.dart';
import '../../state/data.dart';
import '../../ui/widgets.dart';

/// Conversaciones guardadas (las mismas que se ven en la web).
class AiHistoryScreen extends ConsumerWidget {
  const AiHistoryScreen({super.key});

  Future<bool> _confirm(BuildContext context, String title, String body) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(title: Text(title), content: Text(body), actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')), TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Borrar'))]),
      ) ==
      true;

  Future<void> _run(BuildContext context, WidgetRef ref, Future<void> Function() action) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('No se pudo completar. Revisa tu conexión.')));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final history = ref.watch(aiHistoryProvider);
    final items = history.value ?? const <ConversationInfo>[];
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Historial'),
        actions: [
          if (items.isNotEmpty)
            IconButton(
              tooltip: 'Borrar todo',
              icon: const Icon(Icons.delete_sweep_outlined),
              onPressed: () async {
                if (!await _confirm(context, '¿Borrar todo el historial?', 'Se borran tus conversaciones en el teléfono y en la web.') || !context.mounted) return;
                await _run(context, ref, () async {
                  await ref.read(repositoryProvider)!.clearAiConversations();
                  ref.read(chatProvider.notifier).reset();
                  ref.invalidate(aiHistoryProvider);
                });
              },
            ),
        ],
      ),
      body: SafeArea(
        child: history.isLoading && items.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : history.hasError
                ? Center(child: Column(mainAxisSize: MainAxisSize.min, children: [const Text('No se pudo cargar el historial.'), TextButton(onPressed: () => ref.invalidate(aiHistoryProvider), child: const Text('Reintentar'))]))
                : items.isEmpty
                    ? const Center(child: Padding(padding: EdgeInsets.all(28), child: EmptyBox('Todavía no hay conversaciones guardadas.')))
                    : ListView.builder(
                        itemCount: items.length,
                        itemBuilder: (context, i) {
                          final c = items[i];
                          return ListTile(
                            title: Text(c.title, maxLines: 2, overflow: TextOverflow.ellipsis),
                            subtitle: Text(DateFormat('dd/MM/yyyy HH:mm').format(c.updatedAt), style: t.bodySmall),
                            trailing: IconButton(
                              tooltip: 'Borrar',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () async {
                                if (!await _confirm(context, '¿Borrar la conversación?', c.title) || !context.mounted) return;
                                await _run(context, ref, () async {
                                  await ref.read(repositoryProvider)!.deleteAiConversation(c.id);
                                  ref.read(chatProvider.notifier).forget(c.id);
                                  ref.invalidate(aiHistoryProvider);
                                });
                              },
                            ),
                            onTap: () => _run(context, ref, () async {
                              await ref.read(chatProvider.notifier).open(c.id);
                              if (context.mounted) context.pop();
                            }),
                          );
                        },
                      ),
      ),
    );
  }
}
