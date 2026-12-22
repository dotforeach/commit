import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/api/api_client.dart';
import '../../data/attachments.dart';
import '../../state/data.dart';

/// Comprobantes de un movimiento ([transactionId]) o de una deuda ([debtId]).
Future<void> showAttachments(BuildContext context, {String? transactionId, String? debtId}) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => AttachmentsSheet(transactionId: transactionId, debtId: debtId),
    );

class AttachmentsSheet extends ConsumerStatefulWidget {
  const AttachmentsSheet({super.key, this.transactionId, this.debtId});
  final String? transactionId;
  final String? debtId;
  @override
  ConsumerState<AttachmentsSheet> createState() => _AttachmentsSheetState();
}

class _AttachmentsSheetState extends ConsumerState<AttachmentsSheet> {
  bool _busy = false;
  String? _error;

  String get _owner => (widget.transactionId ?? widget.debtId)!;

  Future<void> _guard(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on ApiException catch (e) {
      _error = e.message;
    } on AttachmentException catch (e) {
      _error = e.message;
    } catch (e) {
      _error = 'No se pudo completar: $e';
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _upload(String name, Uint8List bytes) async {
    final mime = detectType(bytes);
    if (mime == null) throw const AttachmentException('Solo se aceptan fotos (JPG, PNG, WebP) y PDF');
    if (bytes.length > maxAttachmentBytes) throw const AttachmentException('El archivo pesa más de 5 MB');
    await ref.read(repositoryProvider)!.addAttachment(transactionId: widget.transactionId, debtId: widget.debtId, name: name.length > 120 ? name.substring(name.length - 120) : name, mime: mime, bytes: bytes);
    ref.invalidate(attachmentsProvider);
  }

  Future<void> _photo(ImageSource source) => _guard(() async {
        // La foto se reduce al tomarla (lado máximo 2200 px, calidad 85): sigue siendo legible y pesa mucho menos.
        final f = await ImagePicker().pickImage(source: source, maxWidth: 2200, maxHeight: 2200, imageQuality: 85);
        if (f == null) return;
        await _upload(f.name, await f.readAsBytes());
      });

  Future<void> _pdf() => _guard(() async {
        final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png', 'webp']);
        if (r.isEmpty) return;
        final f = r.first;
        await _upload(f.name, await File(f.path!).readAsBytes());
      });

  Future<void> _open(Attachment a) => _guard(() async {
        final bytes = await ref.read(repositoryProvider)!.openAttachment(a);
        if (a.isImage && mounted) {
          await showDialog<void>(
            context: context,
            builder: (c) => Dialog(child: InteractiveViewer(child: Image.memory(bytes))),
          );
          return;
        }
        // El PDF se guarda en una carpeta temporal para abrirlo con el visor del teléfono.
        final dir = await getTemporaryDirectory();
        final file = File('${dir.path}/${a.id}.pdf');
        await file.writeAsBytes(bytes, flush: true);
        await OpenFilex.open(file.path, type: 'application/pdf');
      });

  Future<void> _delete(Attachment a) => _guard(() async {
        await ref.read(repositoryProvider)!.deleteAttachment(a);
        ref.invalidate(attachmentsProvider);
      });

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(attachmentsProvider);
    final canWrite = ref.watch(repositoryProvider)?.household.canWrite ?? false;
    final mine = all.value?.where((a) => a.ownerId == _owner).toList() ?? const <Attachment>[];
    final t = Theme.of(context).textTheme;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(24, 0, 24, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Comprobantes', style: t.titleLarge?.copyWith(fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Text('Se cifran en tu teléfono: el servidor no puede verlos. Máximo 5 MB y 10 por elemento.', style: t.bodySmall),
          const SizedBox(height: 12),
          if (all.isLoading) const Center(child: Padding(padding: EdgeInsets.all(16), child: CircularProgressIndicator())),
          if (all.hasValue && mine.isEmpty) const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('Aún no hay comprobantes.')),
          for (final a in mine)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(a.isImage ? Icons.image_outlined : Icons.picture_as_pdf_outlined),
              title: Text(a.name, maxLines: 1, overflow: TextOverflow.ellipsis),
              subtitle: Text('${(a.size / 1024).round()} KB'),
              onTap: _busy ? null : () => _open(a),
              trailing: canWrite ? IconButton(icon: const Icon(Icons.delete_outline), onPressed: _busy ? null : () => _delete(a)) : null,
            ),
          if (_error != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error))),
          if (_busy) const Padding(padding: EdgeInsets.only(top: 8), child: LinearProgressIndicator()),
          if (canWrite) ...[
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.icon(onPressed: _busy ? null : () => _photo(ImageSource.camera), icon: const Icon(Icons.photo_camera_outlined), label: const Text('Tomar foto')),
              OutlinedButton.icon(onPressed: _busy ? null : () => _photo(ImageSource.gallery), icon: const Icon(Icons.photo_library_outlined), label: const Text('Galería')),
              OutlinedButton.icon(onPressed: _busy ? null : _pdf, icon: const Icon(Icons.attach_file), label: const Text('PDF o archivo')),
            ]),
          ],
        ]),
      ),
    );
  }
}
