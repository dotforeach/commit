import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../data/messages.dart';
import '../../state/data.dart';
import '../../state/session.dart';
import '../../ui/widgets.dart';

final messengerProvider = Provider<Messenger?>((ref) {
  final repo = ref.watch(repositoryProvider);
  final me = ref.watch(sessionProvider).me;
  if (repo == null || me == null) return null;
  return Messenger(repo, me.user.id);
});

final unreadProvider = FutureProvider<Unread>((ref) async {
  final m = ref.watch(messengerProvider);
  if (m == null || !(ref.watch(repositoryProvider)?.household.isPersonal == false)) return Unread.empty;
  try {
    return await m.unread();
  } catch (_) {
    return Unread.empty;
  }
});

class MessagesScreen extends ConsumerWidget {
  const MessagesScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final messenger = ref.watch(messengerProvider);
    final unread = ref.watch(unreadProvider).value ?? Unread.empty;
    final me = ref.watch(sessionProvider).me;
    final repo = ref.watch(repositoryProvider);
    return ScreenScaffold(
      title: 'Mensajes',
      onRefresh: () async => ref.invalidate(unreadProvider),
      children: [
        if (messenger == null || repo == null || repo.household.isPersonal)
          const EmptyBox('Los mensajes son para hogares compartidos.\nInvita a alguien desde Perfil → Mi hogar.')
        else
          FutureBuilder(
            future: messenger.members(),
            builder: (context, snap) {
              final others = (snap.data ?? const []).where((m) => m.userId != me?.user.id && m.status == 'ACTIVE').toList();
              return Column(children: [
                EntryRow(title: 'Chat del hogar', subtitle: 'Lo ven todos los miembros', amount: unread.household > 0 ? '${unread.household}' : '', amountColor: Brand.expense, color: Brand.indigo, icon: Icons.groups_outlined, onTap: () => context.push('/chat/household')),
                const SectionHeader('Privados'),
                for (final m in others)
                  EntryRow(
                    title: m.displayName,
                    subtitle: m.username != null ? '@${m.username}' : m.email,
                    amount: (unread.direct[m.userId] ?? 0) > 0 ? '${unread.direct[m.userId]}' : '',
                    amountColor: Brand.expense,
                    color: Brand.indigo,
                    icon: Icons.person_outline,
                    onTap: () => context.push('/chat/${m.userId}'),
                  ),
                if (snap.connectionState == ConnectionState.waiting) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator())),
                if (snap.connectionState == ConnectionState.done && others.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Text('Aún no hay otros miembros activos.')),
              ]);
            },
          ),
      ],
    );
  }
}

class ChatScreen extends ConsumerStatefulWidget {
  const ChatScreen({super.key, required this.conversation});
  final String conversation;
  @override
  ConsumerState<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends ConsumerState<ChatScreen> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  final _messages = <ChatMessage>[];
  Timer? _poll;
  bool _loading = true, _sending = false;
  String? _error;
  String _title = '';

  Messenger? get _m => ref.read(messengerProvider);

  @override
  void initState() {
    super.initState();
    _title = widget.conversation == 'household' ? 'Chat del hogar' : 'Chat';
    _load(first: true);
    // Los mensajes nuevos llegan por consulta periódica mientras el chat está abierto.
    _poll = Timer.periodic(const Duration(seconds: 6), (_) => _load());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load({bool first = false}) async {
    final m = _m;
    if (m == null) return;
    try {
      if (first && widget.conversation != 'household') {
        final peer = (await m.members()).where((x) => x.userId == widget.conversation).firstOrNull;
        if (peer != null && mounted) setState(() => _title = peer.displayName);
      }
      final list = await m.history(widget.conversation);
      if (!mounted) return;
      final changed = list.length != _messages.length || (list.isNotEmpty && _messages.isNotEmpty && list.last.id != _messages.last.id);
      setState(() {
        _messages
          ..clear()
          ..addAll(list);
        _loading = false;
        _error = null;
      });
      if (changed) {
        unawaited(m.markRead(widget.conversation).then((_) => ref.invalidate(unreadProvider)).catchError((_) {}));
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '$e';
        });
      }
    }
  }

  Future<void> _send() async {
    final m = _m;
    final raw = _text.text;
    if (m == null || cleanText(raw).isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final sent = await m.send(widget.conversation, raw);
      _text.clear();
      if (mounted) {
        setState(() {
          _messages.add(sent);
          _error = null;
        });
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = 'No se pudo enviar: $e');
    }
    if (mounted) setState(() => _sending = false);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(_title)),
      body: SafeArea(
        child: Column(children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    controller: _scroll,
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (_messages.isEmpty) const Padding(padding: EdgeInsets.all(24), child: Center(child: Text('Todavía no hay mensajes. Se cifran en tu teléfono.'))),
                      for (final m in _messages)
                        Align(
                          alignment: m.mine ? Alignment.centerRight : Alignment.centerLeft,
                          child: Container(
                            margin: const EdgeInsets.symmetric(vertical: 4),
                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * .78),
                            decoration: BoxDecoration(color: m.mine ? Brand.indigo : scheme.surfaceContainerHighest, borderRadius: BorderRadius.circular(16)),
                            child: Text(m.text ?? '🔒 No se pudo abrir este mensaje', style: TextStyle(color: m.mine ? Colors.white : scheme.onSurface, fontStyle: m.text == null ? FontStyle.italic : null)),
                          ),
                        ),
                    ],
                  ),
          ),
          if (_error != null) Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Text(_error!, style: TextStyle(color: scheme.error))),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: Row(children: [
              Expanded(child: TextField(controller: _text, minLines: 1, maxLines: 4, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(hintText: 'Escribe un mensaje', border: OutlineInputBorder(borderRadius: BorderRadius.all(Radius.circular(24)))))),
              const SizedBox(width: 8),
              IconButton.filled(onPressed: _sending ? null : _send, icon: _sending ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.send)),
            ]),
          ),
        ]),
      ),
    );
  }
}
