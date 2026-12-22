/// Comprobantes (fotos y PDF) de movimientos y deudas. El nombre y el archivo se cifran en el
/// dispositivo: el servidor no los puede leer.
library;

import 'dart:typed_data';

const maxAttachmentBytes = 5 * 1024 * 1024;
const acceptedTypes = ['application/pdf', 'image/jpeg', 'image/png', 'image/webp'];

class AttachmentException implements Exception {
  const AttachmentException(this.message);
  final String message;
  @override
  String toString() => message;
}

/// El tipo según el contenido: el nombre y lo que declare el selector no alcanzan.
String? detectType(Uint8List b) {
  bool has(int offset, List<int> sig) {
    if (b.length < offset + sig.length) return false;
    for (var i = 0; i < sig.length; i++) {
      if (b[offset + i] != sig[i]) return false;
    }
    return true;
  }

  if (has(0, [0x25, 0x50, 0x44, 0x46])) return 'application/pdf';
  if (has(0, [0xff, 0xd8, 0xff])) return 'image/jpeg';
  if (has(0, [0x89, 0x50, 0x4e, 0x47])) return 'image/png';
  if (has(0, [0x52, 0x49, 0x46, 0x46]) && has(8, [0x57, 0x45, 0x42, 0x50])) return 'image/webp';
  return null;
}

/// Tipo con el que se abre un archivo guardado: fuera de la lista, nunca se trata como algo ejecutable.
String safeType(String mime) => acceptedTypes.contains(mime) ? mime : 'application/octet-stream';

class Attachment {
  const Attachment({required this.id, required this.ownerId, required this.keyVersion, required this.name, required this.mime, required this.size});
  final String id;
  final String ownerId;
  final int keyVersion;
  final String name;
  final String mime;
  final int size;
  bool get isImage => mime.startsWith('image/');
}
