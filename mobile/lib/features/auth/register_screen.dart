import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_client.dart';
import '../../core/crypto/key_setup.dart';
import '../../core/crypto/recovery_phrase.dart';
import '../../state/session.dart';
import 'login_screen.dart';

/// Crear cuenta: las claves se generan en el teléfono; al servidor solo llegan claves públicas y datos cifrados.
class RegisterScreen extends ConsumerStatefulWidget {
  const RegisterScreen({super.key});
  @override
  ConsumerState<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends ConsumerState<RegisterScreen> {
  int _step = 0;
  final _name = TextEditingController(), _username = TextEditingController(), _email = TextEditingController(), _password = TextEditingController();
  final _pass = TextEditingController(), _pass2 = TextEditingController();
  final _checks = [TextEditingController(), TextEditingController(), TextEditingController()];
  String _currency = 'USD';
  bool _saved = false, _busy = false;
  String? _error;
  RecoveryPhrase? _codec;
  List<String> _phrase = const [];
  List<int> _positions = const [];

  @override
  void dispose() {
    for (final c in [_name, _username, _email, _password, _pass, _pass2, ..._checks]) {
      c.dispose();
    }
    super.dispose();
  }

  void _fail(String m) => setState(() => _error = m);

  Future<void> _next() async {
    setState(() => _error = null);
    switch (_step) {
      case 0:
        if (_name.text.trim().isEmpty) return _fail('Escribe tu nombre');
        if (!RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$').hasMatch(_email.text.trim())) return _fail('Escribe un email válido');
        if (_password.text.length < 10) return _fail('La contraseña de ingreso necesita al menos 10 caracteres');
        final u = _username.text.trim().toLowerCase().replaceFirst('@', '');
        if (u.isNotEmpty && !RegExp(r'^[a-z0-9._]{3,20}$').hasMatch(u)) return _fail('El usuario: 3 a 20 letras minúsculas, números, _ o .');
        if (u.isNotEmpty) {
          try {
            final r = await ref.read(apiClientProvider).get('/api/users/username-available', query: {'username': u}) as Map<String, dynamic>;
            if (r['available'] != true) return _fail('${r['reason'] ?? 'Ese usuario ya está en uso'}');
          } on ApiException {
            // sin conexión con el servidor: el registro lo vuelve a validar
          }
        }
        setState(() => _step = 1);
      case 1:
        if (_pass.text.length < 12) return _fail('La clave de descifrado necesita al menos 12 caracteres');
        if (_pass.text == _password.text) return _fail('Debe ser distinta de la contraseña de ingreso');
        if (_pass.text != _pass2.text) return _fail('Las claves de descifrado no coinciden');
        final codec = _codec ??= await RecoveryPhrase.load();
        setState(() {
          _phrase = codec.generate();
          _step = 2;
        });
      case 2:
        if (!_saved) return _fail('Confirma que anotaste la frase');
        final all = List.generate(24, (i) => i)..shuffle();
        setState(() {
          _positions = (all.take(3).toList()..sort());
          for (final c in _checks) {
            c.clear();
          }
          _step = 3;
        });
      case 3:
        for (var i = 0; i < 3; i++) {
          if (!_codec!.same(_checks[i].text, _phrase[_positions[i]])) return _fail('La palabra ${_positions[i] + 1} no coincide. Revisa tu frase.');
        }
        await _create();
    }
  }

  Future<void> _create() async {
    setState(() => _busy = true);
    try {
      final u = _username.text.trim().toLowerCase().replaceFirst('@', '');
      await ref.read(sessionProvider.notifier).register(
            RegistrationForm(displayName: _name.text.trim(), username: u.isEmpty ? null : u, email: _email.text.trim().toLowerCase(), password: _password.text, passphrase: _pass.text, recoveryPhrase: _phrase, baseCurrency: _currency),
            _codec!,
          );
    } on ApiException catch (e) {
      if (mounted) _fail(e.message);
    } catch (e) {
      if (mounted) _fail('No pudimos crear la cuenta: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final err = Theme.of(context).colorScheme.error;
    final titles = ['Tu cuenta', 'Clave de descifrado', 'Frase de recuperación', 'Comprobemos tu frase'];
    final subs = [
      'Paso 1 de 4. Con esto entras a Commit.',
      'Paso 2 de 4. Abre tus datos cifrados. Solo tú la conoces: si la pierdes, usa tu frase.',
      'Paso 3 de 4. Anótala en papel y guárdala. Es la única forma de recuperar tu cuenta.',
      'Paso 4 de 4. Escribe las palabras que te pedimos.',
    ];
    return AuthShell(
      title: titles[_step],
      subtitle: subs[_step],
      children: [
        if (_step == 0) ...[
          TextField(controller: _name, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Nombre')),
          const SizedBox(height: 14),
          TextField(controller: _username, autocorrect: false, decoration: const InputDecoration(labelText: 'Usuario (opcional)', prefixText: '@')),
          const SizedBox(height: 14),
          TextField(controller: _email, keyboardType: TextInputType.emailAddress, autocorrect: false, decoration: const InputDecoration(labelText: 'Email')),
          const SizedBox(height: 14),
          TextField(controller: _password, obscureText: true, decoration: const InputDecoration(labelText: 'Contraseña de ingreso (mín. 10)')),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            initialValue: _currency,
            decoration: const InputDecoration(labelText: 'Moneda base'),
            items: [for (final c in ['USD', 'EUR', 'COP', 'MXN', 'ARS']) DropdownMenuItem(value: c, child: Text(c))],
            onChanged: (v) => setState(() => _currency = v ?? 'USD'),
          ),
        ],
        if (_step == 1) ...[
          TextField(controller: _pass, obscureText: true, decoration: const InputDecoration(labelText: 'Clave de descifrado (mín. 12)')),
          const SizedBox(height: 14),
          TextField(controller: _pass2, obscureText: true, decoration: const InputDecoration(labelText: 'Repite la clave de descifrado')),
          const SizedBox(height: 8),
          Text('Mínimo 12 caracteres y distinta de la contraseña de ingreso. Una frase larga es ideal.', style: Theme.of(context).textTheme.bodySmall),
        ],
        if (_step == 2) ...[
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (var i = 0; i < _phrase.length; i++) Chip(label: Text('${i + 1}. ${_phrase[i]}')),
          ]),
          const SizedBox(height: 8),
          TextButton.icon(
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: _phrase.join(' ')));
              if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Copiada. Pégala solo en un lugar seguro.')));
            },
            icon: const Icon(Icons.copy),
            label: const Text('Copiar'),
          ),
          CheckboxListTile(value: _saved, onChanged: (v) => setState(() => _saved = v ?? false), title: const Text('Ya anoté mi frase en un lugar seguro'), controlAffinity: ListTileControlAffinity.leading, contentPadding: EdgeInsets.zero),
        ],
        if (_step == 3)
          for (var i = 0; i < 3; i++) ...[
            TextField(controller: _checks[i], autocorrect: false, decoration: InputDecoration(labelText: 'Palabra n.º ${_positions[i] + 1}')),
            const SizedBox(height: 14),
          ],
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 14), child: Text(_error!, style: TextStyle(color: err))),
        const SizedBox(height: 22),
        FilledButton(
          onPressed: _busy ? null : _next,
          child: _busy ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : Text(_step == 3 ? 'Crear mi cuenta' : 'Continuar'),
        ),
        if (_busy) const Padding(padding: EdgeInsets.only(top: 12), child: Text('Generando tus claves en el teléfono… puede tardar unos segundos.', textAlign: TextAlign.center)),
        const WakingNotice(),
        TextButton(onPressed: _busy ? null : () => _step == 0 ? context.go('/login') : setState(() => _step--), child: Text(_step == 0 ? 'Ya tengo cuenta' : 'Atrás')),
      ],
    );
  }
}
