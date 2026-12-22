import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/app_theme.dart';
import '../../state/data.dart';
import '../../state/session.dart';
import '../../ui/widgets.dart';

class AppNotification {
  const AppNotification({required this.id, required this.title, required this.body, required this.read, required this.createdAt});
  final String id;
  final String title;
  final String body;
  final bool read;
  final DateTime createdAt;
}

/// Avisos de la app. Los de recordatorios llegan cifrados con la clave del hogar (solo se abren los
/// del hogar activo); los del sistema (invitaciones, accesos) llegan en claro.
final notificationsProvider = FutureProvider<List<AppNotification>>((ref) async {
  final repo = ref.watch(repositoryProvider);
  if (repo == null) return const [];
  final res = await ref.read(apiClientProvider).get('/api/me/notifications') as Map<String, dynamic>;
  final out = <AppNotification>[];
  for (final n in (res['items'] as List).cast<Map<String, dynamic>>()) {
    var title = (n['title'] as String?) ?? '';
    var body = (n['body'] as String?) ?? '';
    if (n['payload'] != null && n['keyVersion'] != null) {
      if (n['householdId'] != repo.id) continue;
      try {
        final p = repo.open('reminders', (n['reminderId'] ?? n['id']) as String, n['payload'] as String, (n['keyVersion'] as num).toInt());
        title = (p['title'] as String?) ?? title;
        body = (p['body'] as String?) ?? body;
      } catch (_) {
        continue;
      }
    }
    out.add(AppNotification(id: n['id'] as String, title: title, body: body, read: n['readAt'] != null, createdAt: DateTime.parse(n['createdAt'] as String).toLocal()));
  }
  return out;
});

final unreadCountProvider = Provider<int>((ref) => ref.watch(notificationsProvider).value?.where((n) => !n.read).length ?? 0);

class NotificationsScreen extends ConsumerWidget {
  const NotificationsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(notificationsProvider);
    return ScreenScaffold(
      title: 'Notificaciones',
      onRefresh: () async {
        ref.invalidate(notificationsProvider);
        await ref.read(notificationsProvider.future);
      },
      children: [
        items.view(
          retry: () => ref.invalidate(notificationsProvider),
          data: (list) {
            if (list.isEmpty) return const EmptyBox('No tienes notificaciones');
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (list.any((n) => !n.read))
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () async {
                        await ref.read(apiClientProvider).post('/api/me/notifications/read', <String, dynamic>{});
                        ref.invalidate(notificationsProvider);
                      },
                      icon: const Icon(Icons.done_all),
                      label: const Text('Marcar todas como leídas'),
                    ),
                  ),
                for (final n in list)
                  EntryRow(
                    title: n.title.isEmpty ? 'Aviso' : n.title,
                    subtitle: '${n.body}${n.body.isEmpty ? '' : ' · '}${DateFormat('d MMM, HH:mm', 'es').format(n.createdAt)}',
                    amount: n.read ? '' : '●',
                    amountColor: Brand.expense,
                    color: n.read ? Colors.grey : Theme.of(context).colorScheme.primary,
                    icon: Icons.notifications_none,
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}
