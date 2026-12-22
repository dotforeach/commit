import 'package:material_ui/material_ui.dart';

import '../core/api/api_client.dart';

/// Hoja inferior de formulario: título, campos, error y botón Guardar (con "ocupado").
/// `onSave` devuelve un mensaje de error de validación, o null si guardó (y se cierra la hoja).
class FormSheet extends StatefulWidget {
  const FormSheet({super.key, required this.title, required this.children, required this.onSave, this.saveLabel = 'Guardar', this.onDelete, this.deleteLabel = 'Eliminar', this.deleteConfirm});
  final String title;
  final List<Widget> children;
  final Future<String?> Function() onSave;
  final String saveLabel;
  final Future<void> Function()? onDelete;
  final String deleteLabel;
  final String? deleteConfirm;

  @override
  State<FormSheet> createState() => _FormSheetState();
}

class _FormSheetState extends State<FormSheet> {
  bool _busy = false;
  String? _error;

  Future<void> _run(Future<String?> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final err = await action();
      if (!mounted) return;
      if (err != null) {
        setState(() => _error = err);
      } else {
        Navigator.pop(context, true);
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'No se pudo guardar: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: Text(widget.deleteLabel),
        content: Text(widget.deleteConfirm ?? 'Esta acción no se puede deshacer.'),
        actions: [TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Cancelar')), TextButton(onPressed: () => Navigator.pop(c, true), child: Text(widget.deleteLabel))],
      ),
    );
    if (ok == true) {
      await _run(() async {
        await widget.onDelete!();
        return null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(24, 0, 24, MediaQuery.viewInsetsOf(context).bottom + 20),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
            const SizedBox(height: 16),
            ...widget.children,
            if (_error != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: _busy ? null : () => _run(widget.onSave),
              child: _busy ? const SizedBox(height: 22, width: 22, child: CircularProgressIndicator(strokeWidth: 2.5)) : Text(widget.saveLabel),
            ),
            if (widget.onDelete != null)
              TextButton(onPressed: _busy ? null : _delete, style: TextButton.styleFrom(foregroundColor: Theme.of(context).colorScheme.error), child: Text(widget.deleteLabel)),
          ],
        ),
      ),
    );
  }
}

Future<bool?> showFormSheet(BuildContext context, Widget sheet) => showModalBottomSheet<bool>(context: context, isScrollControlled: true, builder: (_) => sheet);

/// Campo de monto: acepta "1,234.56" y "1.234,56".
Widget amountField(TextEditingController c, String label, {String? prefix, bool autofocus = false}) => TextField(
      controller: c,
      autofocus: autofocus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: InputDecoration(labelText: label, prefixText: prefix == null ? null : '$prefix  '),
    );

Widget gap([double h = 12]) => SizedBox(height: h);

/// Selector de fecha en una fila.
class DateField extends StatelessWidget {
  const DateField({super.key, required this.label, required this.value, required this.onChanged, this.clearable = false});
  final String label;
  final DateTime? value;
  final ValueChanged<DateTime?> onChanged;
  final bool clearable;

  @override
  Widget build(BuildContext context) {
    final text = value == null ? 'Sin fecha' : '${value!.day.toString().padLeft(2, '0')}/${value!.month.toString().padLeft(2, '0')}/${value!.year}';
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 6),
      leading: const Icon(Icons.event_outlined),
      title: Text(label),
      subtitle: Text(text),
      trailing: clearable && value != null ? IconButton(icon: const Icon(Icons.close), onPressed: () => onChanged(null)) : null,
      onTap: () async {
        final d = await showDatePicker(context: context, initialDate: value ?? DateTime.now(), firstDate: DateTime(2000), lastDate: DateTime(2100));
        if (d != null) onChanged(d);
      },
    );
  }
}
