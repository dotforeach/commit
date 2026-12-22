import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../state/profile.dart';
import '../../state/session.dart';

/// Editar perfil: avatar (chico o chica), cédula/DNI/ID fiscal y nota. Se guardan solo en este teléfono.
class EditProfileScreen extends ConsumerStatefulWidget {
  const EditProfileScreen({super.key});
  @override
  ConsumerState<EditProfileScreen> createState() => _EditProfileScreenState();
}

class _EditProfileScreenState extends ConsumerState<EditProfileScreen> {
  final _tax = TextEditingController(), _notes = TextEditingController();
  String _gender = 'boy';
  bool _loaded = false, _busy = false;

  @override
  void dispose() {
    _tax.dispose();
    _notes.dispose();
    super.dispose();
  }

  Widget _avatar(String g) {
    final selected = _gender == g;
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: g == 'girl' ? 'Chica' : 'Chico',
      child: GestureDetector(
        onTap: () => setState(() => _gender = g),
        child: Container(
          width: 76,
          height: 76,
          margin: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(shape: BoxShape.circle, color: scheme.primary.withValues(alpha: .08), border: Border.all(color: selected ? scheme.primary : scheme.outlineVariant, width: selected ? 3 : 1.5)),
          child: Stack(alignment: Alignment.center, children: [
            Text(avatarEmoji(g), style: const TextStyle(fontSize: 38)),
            if (selected) Positioned(right: 0, bottom: 0, child: CircleAvatar(radius: 12, backgroundColor: scheme.primary, child: Icon(Icons.check, size: 16, color: scheme.onPrimary))),
          ]),
        ),
      ),
    );
  }

  Widget _field(TextEditingController c, String label, {int lines = 1}) => TextField(
        controller: c,
        minLines: lines,
        maxLines: lines == 1 ? 1 : 5,
        textCapitalization: lines == 1 ? TextCapitalization.characters : TextCapitalization.sentences,
        decoration: InputDecoration(labelText: label, suffixIcon: ListenableBuilder(listenable: c, builder: (_, _) => c.text.isEmpty ? const SizedBox.shrink() : IconButton(icon: const Icon(Icons.cancel_outlined), tooltip: 'Borrar', onPressed: c.clear))),
      );

  @override
  Widget build(BuildContext context) {
    final p = ref.watch(profileProvider);
    if (!_loaded && p.hasValue) {
      _loaded = true;
      _gender = p.value!.gender;
      _tax.text = p.value!.taxId;
      _notes.text = p.value!.notes;
    }
    final me = ref.watch(sessionProvider).me;
    return Scaffold(
      appBar: AppBar(),
      body: SafeArea(
        child: ListView(padding: const EdgeInsets.fromLTRB(20, 0, 20, 24), children: [
          Center(child: Padding(padding: const EdgeInsets.only(top: 8, bottom: 24), child: Text('Editar perfil', style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w600)))),
          Row(mainAxisAlignment: MainAxisAlignment.center, children: [_avatar('boy'), _avatar('girl')]),
          const SizedBox(height: 24),
          TextField(controller: TextEditingController(text: me?.user.displayName ?? ''), enabled: false, decoration: const InputDecoration(labelText: 'Nombre')),
          const Divider(height: 40),
          Text('Tus datos', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          _field(_tax, 'Cédula, DNI o ID fiscal'),
          const SizedBox(height: 14),
          _field(_notes, 'Notas', lines: 3),
          const SizedBox(height: 10),
          Text('Estos datos se guardan solo en este teléfono, protegidos por el llavero del sistema. No se envían al servidor ni se sincronizan con la web.', style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 24),
          FilledButton(
            style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(56)),
            onPressed: _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    final cur = ref.read(profileProvider).value ?? const ProfileData();
                    await ref.read(profileProvider.notifier).save(cur.copyWith(gender: _gender, taxId: _tax.text.trim(), notes: _notes.text.trim()));
                    if (context.mounted) context.pop();
                  },
            child: const Text('Guardar cambios'),
          ),
        ]),
      ),
    );
  }
}

/// Copia un dato al portapapeles con aviso.
Future<void> copyToClipboard(BuildContext context, String text) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copiado')));
}
