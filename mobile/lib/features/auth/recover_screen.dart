import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../core/crypto/identity.dart';
import '../../core/crypto/key_vault.dart';
import '../../core/crypto/recovery_phrase.dart';
import '../../state/session.dart';
import 'login_screen.dart';

/// Olvidé mi clave de descifrado: la frase de 24 palabras abre las claves y se elige una clave nueva.
class RecoverScreen extends ConsumerStatefulWidget {
  const RecoverScreen({super.key});
  @override
  ConsumerState<RecoverScreen> createState() => _RecoverScreenState();
}

class _RecoverScreenState extends ConsumerState<RecoverScreen> {
  final _phrase = TextEditingController(), _pass = TextEditingController(), _pass2 = TextEditingController();
  Identity? _identity;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _phrase.dispose();
    _pass.dispose();
    _pass2.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final codec = await RecoveryPhrase.load();
      final words = codec.normalize(_phrase.text);
      if (words == null) {
        setState(() => _error = 'La frase no es válida: revisa que sean 24 palabras y que estén bien escritas.');
        return;
      }
      final identity = ref.read(sessionProvider.notifier).openWithRecoveryPhrase(codec, words);
      setState(() => _identity = identity);
      _phrase.clear();
    } on WrongRecoveryPhraseException catch (e) {
      setState(() => _error = e.toString());
    } catch (e) {
      setState(() => _error = 'No pudimos abrir tus claves: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _protect() async {
    if (_pass.text.length < 12) return setState(() => _error = 'La clave necesita al menos 12 caracteres');
    if (_pass.text != _pass2.text) return setState(() => _error = 'Las claves no coinciden');
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(sessionProvider.notifier).finishRecovery(_identity!, _pass.text);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'No pudimos guardar la clave nueva: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final opened = _identity != null;
    return AuthShell(
      title: opened ? 'Elige una clave nueva' : 'Recuperar con mi frase',
      subtitle: opened ? 'Tus claves ya se abrieron. Protégelas con una clave de descifrado nueva.' : 'Escribe tus 24 palabras, separadas por espacios. No importan las tildes ni las mayúsculas.',
      children: [
        if (!opened)
          TextField(controller: _phrase, minLines: 4, maxLines: 6, autocorrect: false, enableSuggestions: false, decoration: const InputDecoration(labelText: 'Frase de recuperación'))
        else ...[
          TextField(controller: _pass, obscureText: true, decoration: const InputDecoration(labelText: 'Clave de descifrado nueva (mín. 12)')),
          const SizedBox(height: 14),
          TextField(controller: _pass2, obscureText: true, decoration: const InputDecoration(labelText: 'Repite la clave nueva')),
        ],
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 14), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        const SizedBox(height: 22),
        FilledButton(onPressed: _busy ? null : (opened ? _protect : _open), child: _busy ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : Text(opened ? 'Guardar y entrar' : 'Abrir mis claves')),
        const WakingNotice(),
        TextButton(onPressed: _busy ? null : () => context.go('/unlock'), child: const Text('Volver')),
      ],
    );
  }
}
