import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/ai/ai_chat.dart';
import '../../data/ai/ai_settings.dart';
import '../../data/period.dart';
import '../../state/ai.dart';
import '../../ui/widgets.dart';

/// Aviso que hay que aceptar antes de habilitar la IA.
const aiDisclaimer = <(String, String)>[
  ('Tus datos salen del teléfono sin cifrar', 'Para responder, el proveedor que elijas recibe tus preguntas y los datos necesarios: montos, fechas, descripciones, notas y nombres de cuentas, categorías, deudas, acreedores, metas e inversiones. El cifrado de conocimiento cero de Commit NO protege lo que envíes a la IA.'),
  ('Las fotos también', 'Si adjuntas una foto, se envía completa al proveedor, con todo lo que se vea en ella (nombres, números de tarjeta, direcciones). Revísala antes. Lo que la IA proponga registrar solo se guarda si tú lo confirmas.'),
  ('Incluye lo compartido', 'En un hogar compartido también se envía lo que registraron las otras personas. Asegúrate de tener su permiso.'),
  ('Rigen las reglas del proveedor', 'Anthropic u OpenRouter (y la empresa del modelo que elijas) pueden guardar, revisar o procesar esa información según sus propios términos y políticas de privacidad, posiblemente fuera de Panamá. Commit no controla eso ni puede borrarlo.'),
  ('Se guarda tu historial', 'Tus conversaciones se guardan cifradas en Commit para que las veas en el teléfono y en la web. Solo tú las ves: ni Commit ni las otras personas del hogar. Puedes borrarlas desde Historial.'),
  ('Tu clave y tus costos', 'Usas tu propia API key y el proveedor te cobra a ti. La clave se guarda solo en el llavero de este teléfono. Cuídala y ponle un límite de gasto.'),
  ('La IA se equivoca', 'Puede dar cifras o consejos incorrectos. No es asesoría financiera, fiscal ni legal: verifica antes de decidir.'),
  ('Bajo tu responsabilidad', 'Activarla y usarla es decisión tuya y bajo tu propia responsabilidad. Puedes desactivarla cuando quieras; lo ya enviado queda sujeto al proveedor.'),
];

class AiSettingsScreen extends ConsumerStatefulWidget {
  const AiSettingsScreen({super.key});
  @override
  ConsumerState<AiSettingsScreen> createState() => _AiSettingsScreenState();
}

class _AiSettingsScreenState extends ConsumerState<AiSettingsScreen> {
  final _key = TextEditingController(), _model = TextEditingController();
  AiProvider? _provider;
  bool _zeroRetention = true, _agreed = false, _busy = false;

  @override
  void dispose() {
    _key.dispose();
    _model.dispose();
    super.dispose();
  }

  void _select(AiProvider p, AiSettings s) {
    _provider = p;
    _key.clear();
    _model.text = s.modelOf(p);
  }

  void _say(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));

  Future<void> _accept(AiSettings s) async {
    await ref.read(aiSettingsProvider.notifier).save(s.copyWith(consentVersion: aiConsentVersion, consentAt: todayIso()));
  }

  Future<void> _save(AiSettings s) async {
    final p = _provider!;
    final key = _key.text.trim().isEmpty ? s.keyOf(p) : _key.text.trim();
    final model = _model.text.trim();
    if (key.isEmpty) return _say('Escribe tu API key de ${p.label}');
    if (model.isEmpty) return _say('Escribe o elige un modelo');
    await ref.read(aiSettingsProvider.notifier).save(s.copyWith(provider: p, keys: {...s.keys, p: key}, models: {...s.models, p: model}, zeroRetention: _zeroRetention));
    if (!mounted) return;
    _key.clear();
    _say('Listo: el asistente usará ${p.label}');
  }

  Future<void> _pickModel(AiSettings s) async {
    final p = _provider!;
    final key = _key.text.trim().isEmpty ? s.keyOf(p) : _key.text.trim();
    if (p == AiProvider.claude && key.isEmpty) return _say('Primero escribe tu API key');
    setState(() => _busy = true);
    try {
      final models = await listModels(ref.read(aiHttpProvider), p, key);
      if (!mounted) return;
      final picked = await showDialog<String>(context: context, builder: (_) => _ModelDialog(models));
      if (picked != null) _model.text = picked;
    } on AiException catch (e) {
      if (mounted) _say(e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _disable() async {
    await ref.read(aiSettingsProvider.notifier).disable();
    if (!mounted) return;
    setState(() {
      _provider = null;
      _agreed = false;
      _zeroRetention = true;
    });
    _say('IA desactivada: se borraron tus claves de este teléfono');
  }

  @override
  Widget build(BuildContext context) {
    final s = ref.watch(aiSettingsProvider).value;
    final t = Theme.of(context).textTheme;
    if (s == null) return const ScreenScaffold(title: 'Asistente IA', children: [Center(child: CircularProgressIndicator())]);
    if (_provider == null) {
      _select(s.provider, s);
      _zeroRetention = s.zeroRetention;
    }
    final p = _provider!;
    final saved = s.keyOf(p);

    return ScreenScaffold(
      title: 'Asistente IA',
      children: [
        Text('Antes de activarlo, lee esto', style: t.titleLarge),
        const SizedBox(height: 8),
        for (final (title, body) in aiDisclaimer) ...[
          Text(title, style: t.titleSmall),
          Text(body, style: t.bodyMedium),
          const SizedBox(height: 10),
        ],
        if (!s.accepted) ...[
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: _agreed,
            onChanged: (v) => setState(() => _agreed = v ?? false),
            title: const Text('Entiendo lo anterior y activo la IA bajo mi propia responsabilidad'),
          ),
          FilledButton(onPressed: _agreed ? () => _accept(s) : null, child: const Text('Aceptar y continuar')),
        ] else ...[
          Text('Aceptaste este aviso el ${s.consentAt}.', style: t.bodySmall),
          const Divider(height: 32),
          SegmentedButton<AiProvider>(
            segments: [for (final x in AiProvider.values) ButtonSegment(value: x, label: Text(x.label))],
            selected: {p},
            onSelectionChanged: (v) => setState(() => _select(v.first, s)),
          ),
          const SizedBox(height: 16),
          TextField(
            key: const Key('ai-key'),
            controller: _key,
            obscureText: true,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(labelText: 'API key de ${p.label}', hintText: saved.isEmpty ? p.keyHint : 'Guardada (termina en ${saved.substring(saved.length > 4 ? saved.length - 4 : 0)}). Escribe otra para cambiarla'),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('ai-model'),
            controller: _model,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(labelText: 'Modelo', hintText: p == AiProvider.claude ? AiProvider.claude.defaultModel : 'proveedor/modelo'),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(onPressed: _busy ? null : () => _pickModel(s), icon: const Icon(Icons.list), label: Text(_busy ? 'Cargando…' : 'Ver modelos disponibles')),
          ),
          if (p == AiProvider.openRouter)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              value: _zeroRetention,
              onChanged: (v) => setState(() => _zeroRetention = v),
              title: const Text('Exigir retención cero'),
              subtitle: const Text('Solo usa proveedores que declaran no guardar ni recolectar tus datos. Algunos modelos (sobre todo gratuitos) dejan de estar disponibles. Guarda para aplicar.'),
            ),
          SwitchListTile(
            key: const Key('ai-business'),
            contentPadding: EdgeInsets.zero,
            value: s.business,
            onChanged: (v) => ref.read(aiSettingsProvider.notifier).save(s.copyWith(business: v)),
            title: const Text('Permitir documentos de Negocio'),
            subtitle: const Text('La IA podrá consultar tus cotizaciones y cobros y preparar borradores. Envía al proveedor nombres de clientes, conceptos e importes. Se aplica al instante.'),
          ),
          const SizedBox(height: 12),
          FilledButton(onPressed: () => _save(s), child: const Text('Guardar y usar')),
          const SizedBox(height: 8),
          TextButton(onPressed: _disable, child: const Text('Desactivar la IA y borrar mis claves')),
        ],
      ],
    );
  }
}

class _ModelDialog extends StatefulWidget {
  const _ModelDialog(this.models);
  final List<({String id, String name})> models;
  @override
  State<_ModelDialog> createState() => _ModelDialogState();
}

class _ModelDialogState extends State<_ModelDialog> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final list = widget.models.where((m) => '${m.id} ${m.name}'.toLowerCase().contains(_q.toLowerCase())).toList();
    return AlertDialog(
      title: const Text('Elegir modelo'),
      content: SizedBox(
        width: double.maxFinite,
        height: 400,
        child: Column(children: [
          TextField(decoration: const InputDecoration(hintText: 'Buscar', prefixIcon: Icon(Icons.search)), onChanged: (v) => setState(() => _q = v)),
          Expanded(
            child: ListView.builder(
              itemCount: list.length,
              itemBuilder: (context, i) => ListTile(contentPadding: EdgeInsets.zero, title: Text(list[i].name), subtitle: Text(list[i].id), onTap: () => Navigator.pop(context, list[i].id)),
            ),
          ),
        ]),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar'))],
    );
  }
}
