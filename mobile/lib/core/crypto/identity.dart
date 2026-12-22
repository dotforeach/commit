import 'dart:typed_data';

import 'package:cipherlib/cipherlib.dart';

import 'aead.dart';
import 'b64.dart';
import 'pq.dart';

/// Claves del usuario: X25519 (clásico) + Ed25519 (firmas) y, si ya migró, X-Wing.
class Identity {
  Identity({
    required this.boxPublicKey,
    required this.boxSecretKey,
    required this.signPublicKey,
    required this.signSecretKey,
    this.pq,
  });
  final Uint8List boxPublicKey;
  final Uint8List boxSecretKey;
  final Uint8List signPublicKey;

  /// Formato libsodium: semilla(32) ‖ pública(32).
  final Uint8List signSecretKey;
  PqKeys? pq;
}

String _sealAad(String context) => 'finanzas:user-keys:v1:$context';

/// Abre las claves privadas (X25519 32 ‖ Ed25519 64). Lanza si la clave derivada es incorrecta o si
/// no corresponden a las públicas registradas.
Identity openPrivateKeys(
  Uint8List blob,
  Uint8List key,
  String context, {
  required Uint8List expectedBoxPublicKey,
  required Uint8List expectedSignPublicKey,
}) {
  final plain = aeadDecrypt(blob, key, _sealAad(context));
  if (plain.length != 96) throw const CryptoException('Claves privadas con formato inválido');
  final boxSecretKey = Uint8List.fromList(plain.sublist(0, 32));
  final signSecretKey = Uint8List.fromList(plain.sublist(32, 96));
  final boxPublicKey = Uint8List.fromList(const X25519().keygen(seed: boxSecretKey).publicKey);
  final signPublicKey = Uint8List.fromList(const Ed25519().publicKey(signSecretKey.sublist(0, 32)));
  if (!bytesEqual(boxPublicKey, expectedBoxPublicKey) || !bytesEqual(signPublicKey, expectedSignPublicKey)) {
    throw const CryptoException('Las claves privadas no corresponden a las públicas registradas');
  }
  return Identity(
    boxPublicKey: boxPublicKey,
    boxSecretKey: boxSecretKey,
    signPublicKey: signPublicKey,
    signSecretKey: signSecretKey,
  );
}
