import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../core/crypto/key_vault.dart';
import '../../core/crypto/recovery_phrase.dart';
import '../../state/session.dart';

/// Frase de recuperación estando desbloqueado: completar la migración poscuántica con la frase actual
/// (si falta) o reemplazarla por una nueva.
class PhraseScreen extends ConsumerStatefulWidget {
  const PhraseScreen({super.key});
  @override
  ConsumerState<PhraseScreen> createState() => _PhraseScreenState();
}

class _PhraseScreenState extends ConsumerState<PhraseScreen> {
  final _current = TextEditingController();
  final _checks = [TextEditingController(), TextEditingController(), TextEditingController()];
  List<String> _phrase = const [];
  List<int> _positions = const [];
  int _step = 0; // 0 inicio, 1 mostrar, 2 comprobar
  bool _saved = false, _busy = false;
  String? _error, _ok;
  RecoveryPhrase? _codec;

  @override
  void dispose() {
    _current.dispose();
    for (final c in _checks) {
      c.dispose();
    }
    super.dispose();
  }

  Future<T?> _guard<T>(Future<T> Function() fn) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      return await fn();
    } on WrongRecoveryPhraseException catch (e) {
      setState(() => _error = e.toString());
    } on ApiException catch (e) {
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    return null;
  }

  Future<void> _complete() async {
    final codec = _codec ??= await RecoveryPhrase.load();
    final words = codec.normalize(_current.text);
    if (words == null) return setState(() => _error = 'La frase no es válida: revisa que sean 24 palabras bien escritas.');
    final done = await _guard(() async {
      await ref.read(sessionProvider.notifier).completeMigrationWithPhrase(codec, words);
      return true;
    });
    if (done == true && mounted) setState(() => _ok = 'Listo: tu cuenta ya está protegida con cifrado poscuántico.');
  }

  Future<void> _startNew() async {
    final codec = _codec ??= await RecoveryPhrase.load();
    setState(() {
      _phrase = codec.generate();
      _saved = false;
      _step = 1;
    });
  }

  Future<void> _save() async {
    for (var i = 0; i < 3; i++) {
      if (!_codec!.same(_checks[i].text, _phrase[_positions[i]])) return setState(() => _error = 'La palabra ${_positions[i] + 1} no coincide.');
    }
    final done = await _guard(() async {
      await ref.read(sessionProvider.notifier).changeRecoveryPhrase(_codec!, _phrase);
      return true;
    });
    if (done == true && mounted) {
      setState(() {
        _ok = 'Listo: tu frase de recuperación nueva ya está activa. La anterior dejó de servir.';
        _step = 0;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final partial = ref.read(sessionProvider.notifier).pqStatus == 'partial';
    return Scaffold(
      appBar: AppBar(title: const Text('Frase de recuperación')),
      body: ListView(padding: const EdgeInsets.all(20), children: [
        if (_ok != null) ...[Text(_ok!, style: const TextStyle(fontWeight: FontWeight.w600)), const SizedBox(height: 16)],
        if (_step == 0) ...[
          if (partial) ...[
            Text('Completar la protección poscuántica', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 8),
            const Text('Escribe tu frase de recuperación actual (24 palabras). Se usa solo para sellar tu clave; no sale del teléfono.'),
            const SizedBox(height: 12),
            TextField(controller: _current, minLines: 3, maxLines: 5, autocorrect: false, enableSuggestions: false, decoration: const InputDecoration(labelText: 'Frase actual')),
            const SizedBox(height: 12),
            FilledButton(onPressed: _busy ? null : _complete, child: const Text('Completar')),
            const Divider(height: 40),
          ],
          Text('Crear una frase nueva', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          const Text('La frase actual dejará de abrir tus claves. Anota la nueva antes de guardarla.'),
          const SizedBox(height: 12),
          OutlinedButton(onPressed: _busy ? null : _startNew, child: const Text('Generar frase nueva')),
        ],
        if (_step == 1) ...[
          Wrap(spacing: 8, runSpacing: 8, children: [for (var i = 0; i < _phrase.length; i++) Chip(label: Text('${i + 1}. ${_phrase[i]}'))]),
          TextButton.icon(onPressed: () => Clipboard.setData(ClipboardData(text: _phrase.join(' '))), icon: const Icon(Icons.copy), label: const Text('Copiar')),
          CheckboxListTile(value: _saved, onChanged: (v) => setState(() => _saved = v ?? false), title: const Text('Ya anoté mi frase en un lugar seguro'), controlAffinity: ListTileControlAffinity.leading, contentPadding: EdgeInsets.zero),
          FilledButton(
            onPressed: !_saved
                ? null
                : () {
                    final all = List.generate(24, (i) => i)..shuffle();
                    setState(() {
                      _positions = all.take(3).toList()..sort();
                      for (final c in _checks) {
                        c.clear();
                      }
                      _step = 2;
                    });
                  },
            child: const Text('Continuar'),
          ),
        ],
        if (_step == 2) ...[
          const Text('Escribe las palabras que te pedimos.'),
          const SizedBox(height: 12),
          for (var i = 0; i < 3; i++) ...[TextField(controller: _checks[i], autocorrect: false, decoration: InputDecoration(labelText: 'Palabra n.º ${_positions[i] + 1}')), const SizedBox(height: 12)],
          FilledButton(onPressed: _busy ? null : _save, child: const Text('Guardar frase nueva')),
        ],
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 14), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        if (_busy) const Padding(padding: EdgeInsets.only(top: 16), child: Center(child: CircularProgressIndicator())),
      ]),
    );
  }
}
