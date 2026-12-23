import 'package:material_ui/material_ui.dart';
import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/export_files.dart';
import '../../data/report.dart';
import 'package:go_router/go_router.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/crypto/key_vault.dart';
import '../../state/session.dart';
import '../../data/backup.dart';
import '../../state/data.dart';
import '../../state/settings.dart';
import '../../ui/version_footer.dart';
import '../../ui/widgets.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(settingsProvider);
    final n = ref.read(settingsProvider.notifier);
    final t = Theme.of(context).textTheme;
    final muted = t.bodySmall?.copyWith(color: t.bodySmall?.color?.withValues(alpha: .6));

    Widget header(String text) => Padding(
          padding: const EdgeInsets.fromLTRB(72, 24, 0, 6),
          child: Text(text, style: t.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.primary)),
        );

    Widget row({required IconData icon, required String title, String? subtitle, Widget? trailing, VoidCallback? onTap}) => InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14),
            child: Row(
              children: [
                SizedBox(width: 52, child: Icon(icon, size: 30)),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [Text(title, style: t.titleMedium), ?(subtitle == null ? null : Text(subtitle, style: muted))],
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
        );

    final themeLabel = switch (s.themeMode) { ThemeMode.light => 'Claro', ThemeMode.dark => 'Oscuro', ThemeMode.system => 'Igual que el sistema' };
    final lockLabel = switch (s.autoLockSeconds) { 0 => 'Al salir de la app', < 0 => 'Nunca', final v => 'Tras ${v >= 60 ? '${v ~/ 60} min' : '$v s'} fuera de la app' };

    return ScreenScaffold(
      title: 'Ajustes',
      padding: const EdgeInsets.fromLTRB(8, 8, 20, 60),
      children: [
        header('General'),
        row(icon: Icons.brightness_6_outlined, title: 'Tema de la app', subtitle: themeLabel, onTap: () => _pickTheme(context, ref)),
        const Divider(),
        header('Seguridad'),
        row(
          icon: Icons.lock_clock_outlined,
          title: 'Bloqueo automático',
          subtitle: '$lockLabel. Al bloquear hay que volver a ingresar la clave de descifrado.',
          onTap: () => _pickLock(context, ref),
        ),
        row(
          icon: Icons.fingerprint,
          title: 'Desbloqueo con huella o rostro',
          subtitle: 'Guarda tu clave derivada en el llavero del dispositivo y la libera solo con tu huella, rostro o el bloqueo de pantalla.',
          trailing: Switch(value: s.biometricUnlock, onChanged: (v) => _toggleBiometric(context, ref, v)),
          onTap: () => _toggleBiometric(context, ref, !s.biometricUnlock),
        ),
        row(icon: Icons.password_outlined, title: 'Cambiar clave de descifrado', subtitle: 'Vuelve a proteger tus claves con una clave nueva. Tus datos no se tocan.', onTap: () => _changePassphrase(context, ref)),
        row(icon: Icons.key_outlined, title: 'Frase de recuperación', subtitle: ref.read(sessionProvider.notifier).pqStatus == 'partial' ? 'Escribe tu frase actual para completar la protección poscuántica, o crea una nueva.' : 'Crea una frase nueva (la anterior dejará de servir).', onTap: () => context.push('/frase')),
        const Divider(),
        header('Inteligencia artificial'),
        row(icon: Icons.auto_awesome_outlined, title: 'Asistente IA', subtitle: 'Usa tu propia API key de Claude u OpenRouter para preguntar por tus datos.', onTap: () => context.push('/asistente/configurar')),
        const Divider(),
        header('Negocio'),
        row(icon: Icons.storefront_outlined, title: 'Negocio (plan Emprendedor)', subtitle: 'Cotizaciones y documentos de cobro para tus clientes. No son facturas fiscales.', onTap: () => context.push('/negocio')),
        const Divider(),
        header('Datos'),
        row(icon: Icons.file_download_outlined, title: 'Exportar respaldo', subtitle: 'Un archivo JSON con todos los datos del hogar, ya descifrados. Guárdalo en un lugar seguro.', onTap: () => _export(context, ref)),
        row(icon: Icons.table_chart_outlined, title: 'Exportar a Excel', subtitle: 'Resumen, movimientos, cuentas y todas las tablas en un .xlsx, ya descifrados.', onTap: () => _exportReport(context, ref, pdf: false)),
        row(icon: Icons.picture_as_pdf_outlined, title: 'Exportar informe en PDF', subtitle: 'Totales, gastos por categoría y movimientos para imprimir o compartir.', onTap: () => _exportReport(context, ref, pdf: true)),
        row(icon: Icons.file_upload_outlined, title: 'Importar respaldo', subtitle: 'Restaura un respaldo de Commit en este hogar sin duplicar lo que ya existe.', onTap: () => _import(context, ref)),
        const Divider(),
        header('Personalización'),
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const Icon(Icons.text_fields),
              const SizedBox(width: 16),
              Expanded(child: Text('Tamaño del texto · ${(s.fontScale * 100).round()} %', style: Theme.of(context).textTheme.titleMedium)),
              TextButton(onPressed: s.fontScale == 1.0 ? null : () => n.setFontScale(1.0), child: const Text('Restablecer')),
            ]),
            Row(children: [
              const Text('A', style: TextStyle(fontSize: 12)),
              Expanded(child: Slider(value: s.fontScale, min: minFontScale, max: maxFontScale, divisions: 10, label: '${(s.fontScale * 100).round()} %', onChanged: n.setFontScale)),
              const Text('A', style: TextStyle(fontSize: 24)),
            ]),
            Text('Así se verá el texto de la app: Gasté B/. 20.83 en el súper.', style: Theme.of(context).textTheme.bodyMedium),
          ]),
        ),
        row(
          icon: Icons.pin_outlined,
          title: 'Redondear montos a enteros',
          subtitle: r'Por ejemplo $20 en lugar de $20.49',
          trailing: Switch(value: s.roundAmounts, onChanged: n.setRoundAmounts),
          onTap: () => n.setRoundAmounts(!s.roundAmounts),
        ),
        const VersionFooter(),
      ],
    );
  }

  Future<void> _pickTheme(BuildContext context, WidgetRef ref) async {
    final n = ref.read(settingsProvider.notifier);
    final current = ref.read(settingsProvider).themeMode;
    final picked = await showDialog<ThemeMode>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Tema de la app'),
        children: [
          for (final (mode, label) in [(ThemeMode.system, 'Igual que el sistema'), (ThemeMode.light, 'Claro'), (ThemeMode.dark, 'Oscuro')])
            ListTile(title: Text(label), trailing: mode == current ? const Icon(Icons.check) : null, onTap: () => Navigator.pop(c, mode)),
        ],
      ),
    );
    if (picked != null) await n.setThemeMode(picked);
  }

  Future<void> _pickLock(BuildContext context, WidgetRef ref) async {
    final n = ref.read(settingsProvider.notifier);
    final current = ref.read(settingsProvider).autoLockSeconds;
    final picked = await showDialog<int>(
      context: context,
      builder: (c) => SimpleDialog(
        title: const Text('Bloqueo automático'),
        children: [
          for (final (secs, label) in [(0, 'Al salir de la app'), (30, 'Tras 30 segundos'), (60, 'Tras 1 minuto'), (300, 'Tras 5 minutos'), (-1, 'Nunca')])
            ListTile(title: Text(label), trailing: secs == current ? const Icon(Icons.check) : null, onTap: () => Navigator.pop(c, secs)),
        ],
      ),
    );
    if (picked != null) await n.setAutoLockSeconds(picked);
  }

  Future<void> _toggleBiometric(BuildContext context, WidgetRef ref, bool on) async {
    final messenger = ScaffoldMessenger.of(context);
    final session = ref.read(sessionProvider.notifier);
    if (!on) {
      await session.setBiometric(false);
      return;
    }
    if (!await ref.read(biometricStoreProvider).available) {
      messenger.showSnackBar(const SnackBar(content: Text('Este dispositivo no tiene huella, rostro ni bloqueo de pantalla configurado')));
      return;
    }
    if (!context.mounted) return;
    final pass = await _askPassphrase(context);
    if (pass == null) return;
    try {
      await session.setBiometric(true, passphrase: pass);
    } on WrongPassphraseException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  Future<void> _changePassphrase(BuildContext context, WidgetRef ref) async {
    final cur = TextEditingController(), next = TextEditingController(), again = TextEditingController();
    String? error;
    final messenger = ScaffoldMessenger.of(context);
    final session = ref.read(sessionProvider.notifier);
    final done = await showDialog<bool>(
      context: context,
      builder: (d) => StatefulBuilder(
        builder: (d, setState) => AlertDialog(
          title: const Text('Cambiar clave de descifrado'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: cur, obscureText: true, decoration: const InputDecoration(labelText: 'Clave actual')),
            TextField(controller: next, obscureText: true, decoration: const InputDecoration(labelText: 'Clave nueva (mín. 12)')),
            TextField(controller: again, obscureText: true, decoration: const InputDecoration(labelText: 'Repite la clave nueva')),
            if (error != null) Padding(padding: const EdgeInsets.only(top: 10), child: Text(error!, style: TextStyle(color: Theme.of(d).colorScheme.error))),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () async {
                if (next.text.length < 12) return setState(() => error = 'La clave nueva necesita al menos 12 caracteres');
                if (next.text != again.text) return setState(() => error = 'Las claves nuevas no coinciden');
                setState(() => error = null);
                try {
                  await session.changePassphrase(cur.text, next.text);
                  if (d.mounted) Navigator.pop(d, true);
                } on WrongPassphraseException catch (e) {
                  setState(() => error = e.toString());
                } catch (e) {
                  setState(() => error = 'No se pudo cambiar: $e');
                }
              },
              child: const Text('Cambiar'),
            ),
          ],
        ),
      ),
    );
    if (done == true) messenger.showSnackBar(const SnackBar(content: Text('Listo: la clave de descifrado cambió')));
  }

  Future<String?> _askPassphrase(BuildContext context) {
    final c = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Confirma tu clave de descifrado'),
        content: TextField(controller: c, obscureText: true, autofocus: true, decoration: const InputDecoration(labelText: 'Clave de descifrado')),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancelar')), TextButton(onPressed: () => Navigator.pop(d, c.text), child: const Text('Activar'))],
      ),
    );
  }

  Future<void> _exportReport(BuildContext context, WidgetRef ref, {required bool pdf}) async {
    final repo = ref.read(repositoryProvider);
    if (repo == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(pdf ? 'Exportar informe' : 'Exportar a Excel'),
        content: const Text('El archivo queda SIN cifrar: cualquiera que lo tenga podrá leer tus finanzas. Guárdalo con cuidado.'),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Exportar'))],
      ),
    );
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final backup = await repo.exportBackup('Commit móvil');
      final report = buildReport(backup);
      final stamp = '${backup['exportedAt']}'.substring(0, 10);
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/commit-${pdf ? 'informe' : 'datos'}-$stamp.${pdf ? 'pdf' : 'xlsx'}');
      await file.writeAsBytes(pdf ? await pdfFile(report) : xlsxFile(backup, report), flush: true);
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: pdf ? 'application/pdf' : 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet')], subject: 'Commit'));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('No se pudo exportar: $e')));
    }
  }

  Future<void> _export(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(repositoryProvider);
    if (repo == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Exportar respaldo'),
        content: const Text('El archivo queda SIN cifrar: cualquiera que lo tenga podrá leer tus finanzas. Guárdalo con cuidado.'),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')), FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Exportar'))],
      ),
    );
    if (ok != true || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final backup = await repo.exportBackup('Commit móvil');
      final dir = await getTemporaryDirectory();
      final stamp = '${backup['exportedAt']}'.substring(0, 10);
      final file = File('${dir.path}/commit-respaldo-$stamp.json');
      await file.writeAsString(const JsonEncoder.withIndent('  ').convert(backup), flush: true);
      await SharePlus.instance.share(ShareParams(files: [XFile(file.path, mimeType: 'application/json')], subject: 'Respaldo de Commit'));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('No se pudo exportar: $e')));
    }
  }

  Future<void> _import(BuildContext context, WidgetRef ref) async {
    final repo = ref.read(repositoryProvider);
    if (repo == null) return;
    final messenger = ScaffoldMessenger.of(context);
    if (!repo.household.canWrite) {
      messenger.showSnackBar(const SnackBar(content: Text('Con tu rol solo puedes ver este hogar.')));
      return;
    }
    try {
      final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['json']);
      if (picked.isEmpty) return;
      final backup = validateBackup(jsonDecode(await File(picked.first.path!).readAsString()));
      final counts = countRows(backup);
      if (!context.mounted) return;
      final ok = await showDialog<bool>(
        context: context,
        builder: (c) => AlertDialog(
          title: const Text('Importar respaldo'),
          content: Text(counts.isEmpty ? 'El respaldo no tiene datos.' : counts.map((e) => '${e.$1}: ${e.$2}').join('\n')),
          actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')), if (counts.isNotEmpty) FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Importar'))],
        ),
      );
      if (ok != true) return;
      messenger.showSnackBar(const SnackBar(content: Text('Importando…')));
      final r = await repo.importBackup(backup);
      refreshAll(ref);
      messenger.showSnackBar(SnackBar(content: Text('Listo: ${r.inserted} nuevos, ${r.skipped} ya existían, ${r.merged} unificados.')));
    } on InvalidBackupException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(e.message)));
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('No se pudo importar: $e')));
    }
  }
}
