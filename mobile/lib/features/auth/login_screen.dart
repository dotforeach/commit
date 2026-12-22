import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api/api_client.dart';
import '../../state/session.dart';
import '../../ui/version_footer.dart';

class AuthShell extends StatelessWidget {
  const AuthShell({super.key, required this.title, required this.subtitle, required this.children});
  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Center(child: Text('🐷', style: TextStyle(fontSize: 56))),
                  const SizedBox(height: 12),
                  Text('Commit', textAlign: TextAlign.center, style: t.displaySmall?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 28),
                  Text(title, textAlign: TextAlign.center, style: t.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 6),
                  Text(subtitle, textAlign: TextAlign.center, style: t.bodyMedium?.copyWith(color: t.bodyMedium?.color?.withValues(alpha: .7))),
                  const SizedBox(height: 28),
                  ...children,
                  const VersionFooter(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Aviso mientras el servidor está despertando (puede tardar 20-30 s).
class WakingNotice extends ConsumerWidget {
  const WakingNotice({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => ValueListenableBuilder<bool>(
        valueListenable: ref.read(apiClientProvider).waking,
        builder: (_, waking, _) => waking
            ? const Padding(
                padding: EdgeInsets.only(top: 16),
                child: Text('El servidor está despertando, esto puede tardar unos segundos…', textAlign: TextAlign.center),
              )
            : const SizedBox.shrink(),
      );
}

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});
  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  bool _busy = false;
  bool _hidden = true;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_email.text.trim().isEmpty || _password.text.isEmpty) {
      setState(() => _error = 'Escribe tu email y tu contraseña');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(sessionProvider.notifier).login(_email.text, _password.text);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AuthShell(
      title: 'Ingresar',
      subtitle: 'Entra con tu email y tu contraseña de ingreso.',
      children: [
        TextField(
          controller: _email,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          textInputAction: TextInputAction.next,
          decoration: const InputDecoration(labelText: 'Email'),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _password,
          obscureText: _hidden,
          autofillHints: const [AutofillHints.password],
          onSubmitted: (_) => _submit(),
          decoration: InputDecoration(
            labelText: 'Contraseña',
            suffixIcon: IconButton(icon: Icon(_hidden ? Icons.visibility_outlined : Icons.visibility_off_outlined), onPressed: () => setState(() => _hidden = !_hidden)),
          ),
        ),
        if (_error != null) Padding(padding: const EdgeInsets.only(top: 14), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
        const SizedBox(height: 22),
        FilledButton(
          onPressed: _busy ? null : _submit,
          child: _busy ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : const Text('Ingresar'),
        ),
        const WakingNotice(),
        const SizedBox(height: 24),
        const SizedBox(height: 8),
        TextButton(onPressed: _busy ? null : () => context.push('/registro'), child: const Text('Crear una cuenta')),
      ],
    );
  }
}
