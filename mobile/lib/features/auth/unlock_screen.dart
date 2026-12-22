import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/crypto/key_vault.dart';
import '../../state/session.dart';
import 'login_screen.dart';

/// Pide la clave de descifrado: con ella se derivan (Argon2id) las claves que abren tus datos.
/// Nunca se envía al servidor.
class UnlockScreen extends ConsumerStatefulWidget {
  const UnlockScreen({super.key});
  @override
  ConsumerState<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends ConsumerState<UnlockScreen> {
  final _pass = TextEditingController();
  bool _busy = false;
  bool _hidden = true;
  bool _biometric = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final can = await ref.read(sessionProvider.notifier).canUnlockWithBiometrics;
      if (!mounted) return;
      setState(() => _biometric = can);
      if (can) await _biometricUnlock();
    });
  }

  @override
  void dispose() {
    _pass.dispose();
    super.dispose();
  }

  Future<void> _biometricUnlock() async {
    setState(() => _busy = true);
    try {
      await ref.read(sessionProvider.notifier).unlockWithBiometrics();
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _unlock() async {
    if (_pass.text.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(sessionProvider.notifier).unlock(_pass.text);
    } on WrongPassphraseException catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } catch (e) {
      if (mounted) setState(() => _error = 'No se pudo desbloquear: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final name = ref.watch(sessionProvider).me?.user.displayName ?? '';
    return AuthShell(
      title: 'Hola, $name',
      subtitle: 'Escribe tu clave de descifrado. Se usa solo en este dispositivo para abrir tus datos: nadie más puede leerlos.',
      children: [
        TextField(
          controller: _pass,
          obscureText: _hidden,
          autofocus: !_biometric,
          onSubmitted: (_) => _unlock(),
          decoration: InputDecoration(
            labelText: 'Clave de descifrado',
            suffixIcon: IconButton(icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined), onPressed: () => setState(() => _hidden = !_hidden)),
          ),
        ),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 14), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        const SizedBox(height: 22),
        FilledButton(
          onPressed: _busy ? null : _unlock,
          child: _busy ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : const Text('Desbloquear'),
        ),
        if (_biometric) ...[
          const SizedBox(height: 12),
          OutlinedButton.icon(
            onPressed: _busy ? null : _biometricUnlock,
            icon: const Icon(Icons.fingerprint),
            label: const Text('Usar huella o rostro'),
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
          ),
        ],
        const SizedBox(height: 12),
        TextButton(onPressed: _busy ? null : () => ref.read(sessionProvider.notifier).logout(), child: const Text('Cerrar sesión')),
        const SizedBox(height: 8),
        TextButton(onPressed: _busy ? null : () => context.push('/recuperar'), child: const Text('¿Olvidaste la clave? Recuperar con mi frase')),
      ],
    );
  }
}
