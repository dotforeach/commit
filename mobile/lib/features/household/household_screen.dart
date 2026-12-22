import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../core/theme/app_theme.dart';
import '../../data/household_repository.dart';
import '../../state/data.dart';
import '../../state/session.dart';
import '../../ui/form_sheet.dart';
import '../../ui/widgets.dart';
import '../settings/profile_screen.dart' show roleLabel;

const _assignable = ['ADMIN', 'MEMBER', 'VIEWER'];

final membersProvider = FutureProvider<List<Member>>((ref) => ref.watch(repositoryProvider)?.members() ?? Future.value(const <Member>[]));
final invitationsProvider = FutureProvider<List<Invitation>>((ref) async {
  final repo = ref.watch(repositoryProvider);
  if (repo == null || !(repo.household.role == 'OWNER' || repo.household.role == 'ADMIN')) return const [];
  return repo.invitations();
});

class MyInvitation {
  const MyInvitation(this.id, this.role, this.from);
  final String id;
  final String role;
  final String from;
}

final myInvitationsProvider = FutureProvider<List<MyInvitation>>((ref) async {
  final res = await ref.watch(apiClientProvider).get('/api/me/invitations') as Map<String, dynamic>;
  return [
    for (final j in (res['items'] as List).cast<Map<String, dynamic>>())
      MyInvitation(j['id'] as String, j['role'] as String, (j['invitedBy'] as Map)['displayName'] as String),
  ];
});

class HouseholdScreen extends ConsumerWidget {
  const HouseholdScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final repo = ref.watch(repositoryProvider);
    final session = ref.watch(sessionProvider);
    final members = ref.watch(membersProvider);
    final sent = ref.watch(invitationsProvider);
    final mine = ref.watch(myInvitationsProvider);
    final me = session.me;
    final t = Theme.of(context).textTheme;
    final isAdmin = repo != null && (repo.household.role == 'OWNER' || repo.household.role == 'ADMIN');
    final names = ref.watch(householdNamesProvider);
    void refresh() {
      ref.invalidate(membersProvider);
      ref.invalidate(invitationsProvider);
      ref.invalidate(myInvitationsProvider);
    }

    return ScreenScaffold(
      title: 'Mi hogar',
      onRefresh: () async => refresh(),
      children: [
        if (repo != null) Text('${names[repo.id] ?? 'Hogar'} · ${repo.household.isPersonal ? 'personal' : 'compartido'} · versión de clave ${repo.household.currentKeyVersion}', style: t.bodyMedium),
        if (ref.watch(vaultProvider).myFingerprint case final fp?) ...[
          const SectionHeader('Mi huella'),
          SoftCard(
            onTap: () => Clipboard.setData(ClipboardData(text: fp)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(fp, style: t.titleMedium?.copyWith(fontFamily: 'monospace')),
              const SizedBox(height: 6),
              Text('Díctasela a quien te va a dar acceso, por otro medio (en persona o por teléfono). Así el servidor no puede hacerse pasar por ti.', style: t.bodySmall),
            ]),
          ),
        ],
        mine.maybeWhen(
          data: (list) => list.isEmpty
              ? const SizedBox.shrink()
              : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const SectionHeader('Invitaciones para ti'),
                  for (final i in list)
                    SoftCard(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('${i.from} te invitó como ${roleLabel(i.role)}', style: t.titleSmall),
                        const SizedBox(height: 8),
                        Row(children: [
                          FilledButton(onPressed: () => _act(context, ref, () => ref.read(sessionProvider.notifier).acceptInvitation(i.id), 'Aceptaste. La otra persona tiene que darte acceso a la clave del hogar: dale tu huella.', refresh), child: const Text('Aceptar')),
                          const SizedBox(width: 8),
                          TextButton(onPressed: () => _act(context, ref, () => ref.read(apiClientProvider).post('/api/me/invitations/${i.id}/decline', <String, dynamic>{}), 'Invitación rechazada', refresh), child: const Text('Rechazar')),
                        ]),
                      ]),
                    ),
                ]),
          orElse: () => const SizedBox.shrink(),
        ),
        const SectionHeader('Miembros'),
        members.view(
          retry: refresh,
          data: (list) => Column(children: [
            for (final m in list)
              EntryRow(
                title: '${m.displayName}${m.userId == me?.user.id ? ' (tú)' : ''}',
                subtitle: '${m.username != null ? '@${m.username} · ' : ''}${roleLabel(m.role)}${m.status == 'PENDING_KEY' ? ' · espera que le des acceso' : ''}',
                amount: m.status == 'PENDING_KEY' ? 'Pendiente' : '',
                amountColor: Brand.expense,
                color: m.status == 'PENDING_KEY' ? Brand.expense : Brand.indigo,
                icon: m.status == 'PENDING_KEY' ? Icons.hourglass_top : Icons.person_outline,
                onTap: isAdmin && m.userId != me?.user.id && m.role != 'OWNER' ? () => _memberActions(context, ref, m, refresh) : null,
              ),
          ]),
        ),
        if (isAdmin) ...[
          SectionHeader('Invitaciones enviadas', actions: [RoundIconButton(icon: Icons.person_add_alt, tooltip: 'Invitar', onPressed: () => showFormSheet(context, const _InviteSheet()))]),
          sent.maybeWhen(
            data: (list) => list.isEmpty
                ? const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('No hay invitaciones pendientes.'))
                : Column(children: [
                    for (final i in list)
                      EntryRow(
                        title: i.username != null ? '@${i.username}' : (i.email ?? ''),
                        subtitle: '${roleLabel(i.role)} · vence ${i.expiresAt.substring(0, 10)}',
                        amount: '',
                        color: Colors.grey,
                        icon: Icons.mail_outline,
                        onLongPress: () => _act(context, ref, () => ref.read(repositoryProvider)!.revokeInvitation(i.id), 'Invitación revocada', refresh),
                      ),
                  ]),
            orElse: () => const SizedBox.shrink(),
          ),
        ],
        const SizedBox(height: 16),
        if (repo != null && !repo.household.isPersonal) OutlinedButton.icon(onPressed: () => context.push('/mensajes'), icon: const Icon(Icons.chat_bubble_outline), label: const Text('Mensajes')),
        OutlinedButton.icon(onPressed: () => showFormSheet(context, const _TokenSheet()), icon: const Icon(Icons.link), label: const Text('Tengo un link de invitación')),
        if (repo != null && !repo.household.isPersonal && repo.household.role != 'OWNER')
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: TextButton(
              onPressed: () async {
                final ok = await _confirm(context, 'Salir del hogar', 'Dejarás de ver los datos de este hogar.');
                if (ok && context.mounted) {
                  await _act(context, ref, () async {
                    await repo.leave(me!.user.id);
                    await ref.read(sessionProvider.notifier).reloadMe();
                  }, 'Saliste del hogar', refresh);
                }
              },
              child: const Text('Salir de este hogar'),
            ),
          ),
      ],
    );
  }

  Future<bool> _confirm(BuildContext context, String title, String body) async =>
      await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(title: Text(title), content: Text(body), actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Continuar'))]),
      ) ??
      false;

  Future<void> _act(BuildContext context, WidgetRef ref, Future<void> Function() action, String done, VoidCallback refresh) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await action();
      refresh();
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } on ApiException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('$e')));
    }
  }

  void _memberActions(BuildContext context, WidgetRef ref, Member m, VoidCallback refresh) {
    final repo = ref.read(repositoryProvider)!;
    showModalBottomSheet<void>(
      context: context,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(m.displayName, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 8),
            Text('Huella de ${m.displayName}', style: Theme.of(context).textTheme.bodySmall),
            Text(m.fingerprint ?? 'Todavía no tiene claves', style: const TextStyle(fontFamily: 'monospace', fontSize: 16)),
            const SizedBox(height: 12),
            if (m.status == 'PENDING_KEY')
              FilledButton.icon(
                icon: const Icon(Icons.key),
                label: const Text('Dar acceso (ya verifiqué su huella)'),
                onPressed: () async {
                  Navigator.pop(sheet);
                  await _act(context, ref, () => repo.grantAccess(m), 'Acceso concedido', refresh);
                },
              ),
            DropdownButtonFormField<String>(
              initialValue: m.role,
              decoration: const InputDecoration(labelText: 'Rol'),
              items: [for (final r in _assignable) DropdownMenuItem(value: r, child: Text(roleLabel(r)))],
              onChanged: (v) async {
                if (v == null || v == m.role) return;
                Navigator.pop(sheet);
                await _act(context, ref, () => repo.setMemberRole(m, v), 'Rol actualizado', refresh);
              },
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              icon: const Icon(Icons.person_remove_outlined),
              label: const Text('Quitar del hogar'),
              onPressed: () async {
                Navigator.pop(sheet);
                final ok = await _confirm(context, 'Quitar a ${m.displayName}', 'Se le quita el acceso y se rota la clave del hogar: lo que se cree desde ahora ya no lo podrá leer.');
                if (ok && context.mounted) {
                  await _act(context, ref, () async {
                    await repo.removeMember(m);
                    await ref.read(sessionProvider.notifier).reloadMe();
                  }, 'Persona quitada y clave rotada', refresh);
                }
              },
            ),
          ]),
        ),
      ),
    );
  }
}

class _InviteSheet extends ConsumerStatefulWidget {
  const _InviteSheet();
  @override
  ConsumerState<_InviteSheet> createState() => _InviteSheetState();
}

class _InviteSheetState extends ConsumerState<_InviteSheet> {
  final _who = TextEditingController();
  String _role = 'MEMBER';
  String? _link;
  @override
  void dispose() {
    _who.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
        title: 'Invitar al hogar',
        saveLabel: _link == null ? 'Invitar' : 'Listo',
        onSave: () async {
          if (_link != null) return null;
          final who = parseInvitee(_who.text);
          if (who == null) return 'Escribe un email o un @usuario válido';
          final token = await ref.read(repositoryProvider)!.invite(email: who.email, username: who.username, role: _role);
          ref.invalidate(invitationsProvider);
          if (token == null) return null; // por @usuario: le llega el aviso dentro de la app
          setState(() => _link = token);
          await Clipboard.setData(ClipboardData(text: token));
          return 'Invitación creada. El código se copió al portapapeles: envíaselo a la persona (solo se muestra ahora):\n$token';
        },
        children: [
          TextField(controller: _who, autofocus: true, keyboardType: TextInputType.emailAddress, decoration: const InputDecoration(labelText: 'Email o @usuario')),
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _role,
            decoration: const InputDecoration(labelText: 'Rol'),
            items: [for (final r in _assignable) DropdownMenuItem(value: r, child: Text(roleLabel(r)))],
            onChanged: (v) => setState(() => _role = v!),
          ),
        ],
      );
}

class _TokenSheet extends ConsumerStatefulWidget {
  const _TokenSheet();
  @override
  ConsumerState<_TokenSheet> createState() => _TokenSheetState();
}

class _TokenSheetState extends ConsumerState<_TokenSheet> {
  final _c = TextEditingController();
  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
        title: 'Aceptar invitación',
        saveLabel: 'Aceptar',
        onSave: () async {
          var v = _c.text.trim();
          final fromLink = Uri.tryParse(v)?.queryParameters['token'];
          if (fromLink != null) v = fromLink;
          if (v.length < 20) return 'Pega el link o el código de la invitación';
          await ref.read(sessionProvider.notifier).acceptToken(v);
          ref.invalidate(membersProvider);
          return null;
        },
        children: [TextField(controller: _c, autofocus: true, decoration: const InputDecoration(labelText: 'Link o código'))],
      );
}
