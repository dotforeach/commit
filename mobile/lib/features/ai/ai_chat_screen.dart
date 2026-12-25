import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';

import '../../data/ai/ai_chat.dart';
import '../../data/attachments.dart';
import '../../state/ai.dart';
import '../../state/data.dart';
import '../../ui/widgets.dart';
import 'ai_usage_screen.dart';
import 'draft_card.dart';

const _suggestions = ['¿En qué gasté más este mes?', 'Compara mis gastos con el mes pasado', '¿Cómo voy con mi presupuesto?', '¿Qué deuda me conviene pagar primero?'];

/// Chat para preguntar por los datos propios, con el proveedor y la clave de la persona.
class AiChatScreen extends ConsumerStatefulWidget {
  const AiChatScreen({super.key});
  @override
  ConsumerState<AiChatScreen> createState() => _AiChatScreenState();
}

class _AiChatScreenState extends ConsumerState<AiChatScreen> {
  final _input = TextEditingController();
  ChatImage? _image;

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _send([String? text]) {
    final q = (text ?? _input.text).trim();
    final image = _image;
    if ((q.isEmpty && image == null) || ref.read(chatProvider).busy) return;
    _input.clear();
    setState(() => _image = null);
    ref.read(chatProvider.notifier).send(q, image: image);
  }

  Future<void> _attach() async {
    final messenger = ScaffoldMessenger.of(context);
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (c) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(leading: const Icon(Icons.photo_camera_outlined), title: const Text('Tomar foto'), onTap: () => Navigator.pop(c, ImageSource.camera)),
          ListTile(leading: const Icon(Icons.photo_library_outlined), title: const Text('Elegir de la galería'), onTap: () => Navigator.pop(c, ImageSource.gallery)),
        ]),
      ),
    );
    if (source == null) return;
    try {
      final file = await ImagePicker().pickImage(source: source, maxWidth: 1568, maxHeight: 1568, imageQuality: 80);
      if (file == null) return;
      final bytes = await file.readAsBytes();
      final mime = detectType(bytes);
      if (mime == null || !mime.startsWith('image/') || bytes.length > maxAttachmentBytes) {
        messenger.showSnackBar(const SnackBar(content: Text('Usa una foto JPG, PNG o WebP de hasta 5 MB')));
        return;
      }
      if (mounted) setState(() => _image = (bytes: bytes, mime: mime));
    } catch (_) {
      messenger.showSnackBar(const SnackBar(content: Text('No se pudo abrir la foto')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(aiSettingsProvider).value;
    final chat = ref.watch(chatProvider);
    final canWrite = ref.watch(repositoryProvider)?.household.canWrite ?? false;
    final t = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    final asked = chat.messages.where((m) => m.mine).length;
    final spent = [for (final m in chat.messages) ?m.usage];

    return Scaffold(
      appBar: AppBar(
        title: const Text('Asistente'),
        actions: [
          if (chat.messages.isNotEmpty) IconButton(tooltip: 'Nueva conversación', icon: const Icon(Icons.add_comment_outlined), onPressed: () => ref.read(chatProvider.notifier).reset()),
          IconButton(tooltip: 'Historial', icon: const Icon(Icons.history), onPressed: () => context.push('/asistente/historial')),
          IconButton(tooltip: 'Consumo', icon: const Icon(Icons.data_usage), onPressed: () => context.push('/asistente/consumo')),
          IconButton(tooltip: 'Configurar IA', icon: const Icon(Icons.tune), onPressed: () => context.push('/asistente/configurar')),
        ],
      ),
      body: SafeArea(
        child: settings == null
            ? const Center(child: CircularProgressIndicator())
            : !settings.ready && chat.messages.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        const EmptyBox('Pregúntale a una IA por tus gastos, deudas y presupuesto.\nNecesitas tu propia API key de Claude o de OpenRouter.'),
                        const SizedBox(height: 20),
                        FilledButton(onPressed: () => context.push('/asistente/configurar'), child: const Text('Configurar')),
                      ]),
                    ),
                  )
                : Column(children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                      child: Text('${settings.provider.label} · ${settings.modelOf(settings.provider)}. Puede equivocarse: verifica las cifras.', textAlign: TextAlign.center, style: t.bodySmall),
                    ),
                    if (chat.unsaved)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                        child: Text('Parte de esta conversación no se pudo guardar en el historial.', textAlign: TextAlign.center, style: t.bodySmall?.copyWith(color: colors.error)),
                      ),
                    if (asked > 0)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                        child: Text(
                          'Esta conversación: ${messagesLabel(asked)} · entrada ${tokens(spent.fold(0, (s, u) => s + u.input))} · salida ${tokens(spent.fold(0, (s, u) => s + u.output))} tokens',
                          textAlign: TextAlign.center,
                          style: t.labelMedium,
                        ),
                      ),
                    Expanded(
                      child: chat.messages.isEmpty
                          ? ListView(padding: const EdgeInsets.all(20), children: [
                              for (final s in _suggestions) Padding(padding: const EdgeInsets.only(bottom: 10), child: OutlinedButton(onPressed: () => _send(s), child: Text(s))),
                            ])
                          // Invertida: lo último queda siempre a la vista.
                          : ListView.builder(
                              reverse: true,
                              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                              itemCount: chat.messages.length + (chat.busy ? 1 : 0),
                              itemBuilder: (context, i) {
                                if (chat.busy && i == 0) {
                                  return const Padding(
                                    padding: EdgeInsets.all(12),
                                    child: Row(children: [SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)), SizedBox(width: 12), Text('Consultando tus datos…')]),
                                  );
                                }
                                final m = chat.messages[chat.messages.length - 1 - (i - (chat.busy ? 1 : 0))];
                                final bubble = Align(
                                  alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
                                  child: Container(
                                    margin: EdgeInsets.only(bottom: 10, left: m.mine ? 48 : 0, right: m.mine ? 0 : 24),
                                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                                    decoration: BoxDecoration(
                                      color: m.error ? colors.errorContainer : m.mine ? colors.primaryContainer : colors.surfaceContainerHighest,
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                                      if (m.image != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: ClipRRect(borderRadius: BorderRadius.circular(10), child: Image.memory(m.image!.bytes, height: 160, errorBuilder: (_, _, _) => const Icon(Icons.image_outlined)))),
                                      if (m.photo) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('📷 Se envió con una foto', style: t.labelSmall?.copyWith(color: colors.onPrimaryContainer))),
                                      SelectableText(m.text, style: t.bodyLarge?.copyWith(color: m.error ? colors.onErrorContainer : m.mine ? colors.onPrimaryContainer : colors.onSurface)),
                                      if (m.usage case final u?) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Entrada ${tokens(u.input)} · Salida ${tokens(u.output)} tokens', style: t.labelSmall)),
                                    ]),
                                  ),
                                );
                                if (m.past.isNotEmpty) {
                                  return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [bubble, for (final d in m.past) PastDraftCard(d)]);
                                }
                                if (m.drafts.isEmpty) return bubble;
                                return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [bubble, for (final d in m.drafts) DraftCard(d, key: ValueKey(d.id))]);
                              },
                            ),
                    ),
                    if (_image != null)
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Row(children: [
                          const Icon(Icons.image_outlined),
                          const SizedBox(width: 8),
                          const Expanded(child: Text('Foto lista: se enviará con tu mensaje')),
                          IconButton(tooltip: 'Quitar foto', icon: const Icon(Icons.close), onPressed: () => setState(() => _image = null)),
                        ]),
                      ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 4, 8, 12),
                      child: Row(children: [
                        IconButton(tooltip: 'Adjuntar foto', icon: const Icon(Icons.add_a_photo_outlined), onPressed: chat.busy ? null : _attach),
                        Expanded(
                          child: TextField(
                            controller: _input,
                            minLines: 1,
                            maxLines: 4,
                            textInputAction: TextInputAction.send,
                            onSubmitted: (_) => _send(),
                            decoration: InputDecoration(hintText: canWrite ? 'Pregunta o registra un gasto' : 'Pregunta por tus finanzas'),
                          ),
                        ),
                        IconButton(tooltip: 'Enviar', icon: const Icon(Icons.send), onPressed: chat.busy ? null : () => _send()),
                      ]),
                    ),
                  ]),
      ),
    );
  }
}
