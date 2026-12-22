import 'dart:convert';
import 'dart:typed_data';

import 'package:cipherlib/cipherlib.dart';
import 'package:hashlib/random.dart';

import 'b64.dart';

/// Formato: versión(1) ‖ nonce(24) ‖ ciphertext+tag. Ver docs/arquitectura-cifrado.md.
const int _formatVersion = 1;
const int _nonceBytes = 24;

class CryptoException implements Exception {
  const CryptoException(this.message);
  final String message;
  @override
  String toString() => message;
}

Uint8List aeadEncrypt(List<int> plaintext, List<int> key, String aad) {
  final nonce = randomBytes(_nonceBytes);
  final cipher = XChaCha20Poly1305(key);
  try {
    final sealed = cipher.encrypt(plaintext, nonce: nonce, aad: utf8Bytes(aad));
    return concatBytes([
      [_formatVersion],
      nonce,
      sealed,
    ]);
  } finally {
    cipher.dispose();
  }
}

/// Lanza [CryptoException] si la clave es incorrecta, el dato fue alterado o el AAD no coincide.
Uint8List aeadDecrypt(List<int> blob, List<int> key, String aad) {
  if (blob.isEmpty || blob[0] != _formatVersion) throw const CryptoException('Formato de cifrado desconocido');
  if (blob.length < 1 + _nonceBytes + 16) throw const CryptoException('Dato cifrado incompleto');
  final nonce = blob.sublist(1, 1 + _nonceBytes);
  final cipherText = blob.sublist(1 + _nonceBytes);
  final cipher = XChaCha20Poly1305(key);
  try {
    return cipher.decrypt(cipherText, nonce: nonce, aad: utf8Bytes(aad));
  } on AuthenticationException {
    throw const CryptoException('No se pudo descifrar: clave o datos incorrectos');
  } finally {
    cipher.dispose();
  }
}

/// AAD que ata un payload a su fila: si el servidor lo mueve de fila u hogar, no descifra.
String payloadAad(String table, String id, String householdId, int keyVersion) =>
    '$table:$id:$householdId:$keyVersion';

Uint8List encryptPayload(Object? data, List<int> key, String aad) => aeadEncrypt(utf8Bytes(jsonEncode(data)), key, aad);

/// Descifra y devuelve el JSON (mapa o lista).
dynamic decryptPayload(List<int> blob, List<int> key, String aad) =>
    jsonDecode(utf8.decode(aeadDecrypt(blob, key, aad)));
