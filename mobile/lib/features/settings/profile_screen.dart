import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../state/data.dart';
import '../../state/profile.dart';
import '../../ui/form_sheet.dart';
import 'edit_profile_screen.dart';
import '../../state/session.dart';
import '../../ui/widgets.dart';

String roleLabel(String role) => switch (role) {
      'OWNER' => 'Dueño',
      'ADMIN' => 'Administrador',
      'MEMBER' => 'Miembro',
      _ => 'Solo lectura',
    };

class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = ref.watch(sessionProvider).me;
    final repo = ref.watch(repositoryProvider);
    final names = ref.watch(householdNamesProvider);
    final t = Theme.of(context).textTheme;
    if (me == null) return const SizedBox.shrink();
    final profile = ref.watch(profileProvider).value ?? const ProfileData();
    final pq = me.keys.pqEncryptedSeed != null;
    return ScreenScaffold(
      title: 'Perfil',
      children: [
        Align(alignment: Alignment.centerRight, child: RoundIconButton(icon: Icons.edit_outlined, tooltip: 'Editar perfil', onPressed: () => context.push('/perfil/editar'))),
        Center(
          child: Container(
            width: 92,
            height: 92,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: Theme.of(context).colorScheme.primary.withValues(alpha: .08), border: Border.all(color: Theme.of(context).colorScheme.primary, width: 2)),
            child: Text(avatarEmoji(profile.gender), style: const TextStyle(fontSize: 46)),
          ),
        ),
        const SizedBox(height: 16),
        Text(me.user.displayName, textAlign: TextAlign.center, style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
        Text(me.user.email, textAlign: TextAlign.center, style: t.bodyMedium),
        if (me.user.username != null) Text('@${me.user.username}', textAlign: TextAlign.center, style: t.bodyMedium),
        const SizedBox(height: 24),
        SectionHeader('A qué me dedico', actions: [RoundIconButton(icon: Icons.add, tooltip: 'Agregar', onPressed: () => showFormSheet(context, _JobSheet(profile: profile, ref: ref)))]),
        if (profile.jobs.isEmpty) const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('Agrega tu trabajo u ocupación.')),
        for (var i = 0; i < profile.jobs.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: SoftCard(onTap: () => showFormSheet(context, _JobSheet(profile: profile, ref: ref, index: i)), child: Row(children: [const Icon(Icons.work_outline), const SizedBox(width: 14), Expanded(child: Text(profile.jobs[i], style: t.titleMedium)), const Icon(Icons.chevron_right)])),
          ),
        if (profile.taxId.isNotEmpty || profile.notes.isNotEmpty) ...[
          const SizedBox(height: 12),
          const SectionHeader('Datos del perfil'),
          if (profile.taxId.isNotEmpty) _DataRow(label: 'Cédula, DNI o ID fiscal', value: profile.taxId, copy: true),
          if (profile.notes.isNotEmpty) _DataRow(label: 'Notas', value: profile.notes),
        ],
        const SizedBox(height: 28),
        SoftCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Hogar activo', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Text(repo == null ? '—' : '${names[repo.id] ?? ''} · ${repo.household.isPersonal ? 'Personal' : 'Compartido'} · ${roleLabel(repo.household.role)} · ${repo.baseCurrency}'),
              if (me.households.where((h) => h.isActive).length > 1) ...[
                const SizedBox(height: 8),
                TextButton.icon(onPressed: () => _switchHousehold(context, ref), icon: const Icon(Icons.swap_horiz), label: const Text('Cambiar de hogar')),
              ],
              TextButton.icon(onPressed: () => context.push('/hogar'), icon: const Icon(Icons.groups_outlined), label: const Text('Mi hogar: miembros e invitaciones')),
              const SizedBox(height: 16),
              Text('Cifrado', style: t.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Text(pq ? 'Poscuántico híbrido activo (X25519 + ML-KEM-768).' : 'Cifrado clásico (X25519). Activa el poscuántico desde la web.'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SoftCard(
          onTap: () => context.push('/ajustes'),
          child: Row(children: [const Icon(Icons.settings_outlined), const SizedBox(width: 16), Expanded(child: Text('Ajustes', style: t.titleMedium)), const Icon(Icons.chevron_right)]),
        ),
        const SizedBox(height: 16),
        FilledButton.tonalIcon(onPressed: () => ref.read(sessionProvider.notifier).lock(), icon: const Icon(Icons.lock_outline), label: const Text('Bloquear')),
        const SizedBox(height: 12),
        OutlinedButton.icon(
          onPressed: () async {
            final ok = await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                title: const Text('Cerrar sesión'),
                content: const Text('Se borra todo lo guardado en este dispositivo. Tus datos siguen cifrados en el servidor.'),
                actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')), TextButton(onPressed: () => Navigator.pop(c, true), child: const Text('Cerrar sesión'))],
              ),
            );
            if (ok == true) await ref.read(sessionProvider.notifier).logout();
          },
          icon: const Icon(Icons.logout),
          label: const Text('Cerrar sesión'),
          style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(54), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
        ),
      ],
    );
  }

  Future<void> _switchHousehold(BuildContext context, WidgetRef ref) async {
    final me = ref.read(sessionProvider).me!;
    final names = ref.read(householdNamesProvider);
    final current = ref.read(repositoryProvider)?.id;
    final picked = await showDialog<String>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Cambiar de hogar'),
        children: [
          for (final h in me.households.where((h) => h.isActive))
            ListTile(
              leading: Icon(h.isPersonal ? Icons.person_outline : Icons.groups_outlined),
              title: Text(names[h.id] ?? 'Hogar'),
              subtitle: Text('${roleLabel(h.role)} · ${h.baseCurrency}'),
              trailing: h.id == current ? const Icon(Icons.check) : null,
              onTap: () => Navigator.pop(c, h.id),
            ),
        ],
      ),
    );
    if (picked != null && picked != current) {
      try {
        await ref.read(sessionProvider.notifier).setActiveHousehold(picked);
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }
}


class _DataRow extends StatelessWidget {
  const _DataRow({required this.label, required this.value, this.copy = false});
  final String label, value;
  final bool copy;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(vertical: 12),
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: Theme.of(context).dividerColor))),
        child: Row(children: [
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(label.toUpperCase(), style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.primary, letterSpacing: 1)), const SizedBox(height: 4), Text(value)])),
          if (copy) RoundIconButton(icon: Icons.copy, tooltip: 'Copiar', onPressed: () => copyToClipboard(context, value)),
        ]),
      );
}

class _JobSheet extends StatefulWidget {
  const _JobSheet({required this.profile, required this.ref, this.index});
  final ProfileData profile;
  final WidgetRef ref;
  final int? index;
  @override
  State<_JobSheet> createState() => _JobSheetState();
}

class _JobSheetState extends State<_JobSheet> {
  late final _c = TextEditingController(text: widget.index == null ? '' : widget.profile.jobs[widget.index!]);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FormSheet(
        title: widget.index == null ? 'Nuevo trabajo' : 'Editar trabajo',
        onSave: () async {
          final v = _c.text.trim();
          if (v.isEmpty) return 'Escribe a qué te dedicas';
          final jobs = [...widget.profile.jobs];
          widget.index == null ? jobs.add(v) : jobs[widget.index!] = v;
          await widget.ref.read(profileProvider.notifier).save(widget.profile.copyWith(jobs: jobs));
          return null;
        },
        onDelete: widget.index == null
            ? null
            : () async {
                final jobs = [...widget.profile.jobs]..removeAt(widget.index!);
                await widget.ref.read(profileProvider.notifier).save(widget.profile.copyWith(jobs: jobs));
              },
        children: [TextField(controller: _c, autofocus: true, textCapitalization: TextCapitalization.sentences, decoration: const InputDecoration(labelText: 'Trabajo u ocupación', hintText: 'Ej.: Desarrollador de software'))],
      );
}
