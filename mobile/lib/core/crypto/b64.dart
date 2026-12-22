import 'dart:convert';
import 'dart:typed_data';

/// Base64 estándar (con relleno), igual que `libsodium base64_variants.ORIGINAL`.
String toBase64(List<int> bytes) => base64.encode(bytes);

Uint8List fromBase64(String value) => Uint8List.fromList(base64.decode(value));

Uint8List utf8Bytes(String s) => Uint8List.fromList(utf8.encode(s));

Uint8List concatBytes(Iterable<List<int>> parts) {
  final out = BytesBuilder(copy: false);
  for (final p in parts) {
    out.add(p);
  }
  return out.toBytes();
}

bool bytesEqual(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}
