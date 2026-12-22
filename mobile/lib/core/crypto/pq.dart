import 'dart:typed_data';

import 'package:cipherlib/cipherlib.dart';

import 'aead.dart';
import 'b64.dart';

/// Cifrado poscuántico híbrido X-Wing (X25519 + ML-KEM-768, draft-connolly-cfrg-xwing-kem-11).
/// Equivale a `frontend/src/app/core/crypto/pq.ts` y `backend/src/common/pq-seal.ts`.
const int pqSeedBytes = 32;
const int pqPublicKeyBytes = 1216;
const int pqCipherTextBytes = 1120;
const int _pqFormat = 0x02;

class PqKeys {
  PqKeys({required this.seed, required this.publicKey});
  final Uint8List seed;
  final Uint8List publicKey;
}

Uint8List pqPublicKey(Uint8List seed) {
  if (seed.length != pqSeedBytes) throw const CryptoException('Semilla poscuántica inválida');
  return Uint8List.fromList(const XWing().keygen(seed: seed).encapsulationKey);
}

/// Abre un sobre `0x02 ‖ ct X-Wing(1120) ‖ AEAD`. El secreto compartido es la clave del AEAD.
Uint8List pqOpen(Uint8List blob, Uint8List seed, String aad) {
  if (blob.isEmpty || blob[0] != _pqFormat || blob.length < 1 + pqCipherTextBytes + 1) {
    throw const CryptoException('Formato poscuántico desconocido');
  }
  final cipherText = blob.sublist(1, 1 + pqCipherTextBytes);
  final sharedSecret = Uint8List.fromList(const XWing().decaps(seed, cipherText).bytes);
  return aeadDecrypt(blob.sublist(1 + pqCipherTextBytes), sharedSecret, aad);
}

/// Sella un dato para quien tenga la clave pública X-Wing.
Uint8List pqSeal(Uint8List plaintext, Uint8List recipientPublicKey, String aad) {
  if (recipientPublicKey.length != pqPublicKeyBytes) throw const CryptoException('Clave pública poscuántica inválida');
  final r = const XWing().encaps(recipientPublicKey);
  final sealed = aeadEncrypt(plaintext, r.sharedSecret.bytes, aad);
  return concatBytes([
    [_pqFormat],
    r.cipherText,
    sealed,
  ]);
}

/// Mensaje que la persona firma con su Ed25519 para publicar su clave X-Wing.
Uint8List pqKeySignedMessage(String userId, int keyVersion, Uint8List publicKey) =>
    concatBytes([utf8Bytes('finanzas:pq-key:v1:$userId:$keyVersion:'), publicKey]);

/// La clave X-Wing de alguien solo se usa si la firmó su Ed25519 (la de la huella).
bool verifyPqPublicKey({
  required String userId,
  required int keyVersion,
  required Uint8List publicKey,
  required Uint8List signature,
  required Uint8List signPublicKey,
}) {
  if (publicKey.length != pqPublicKeyBytes) return false;
  return const Ed25519().verify(signPublicKey, pqKeySignedMessage(userId, keyVersion, publicKey), signature);
}

String pqSeedAad(String context) => 'finanzas:pq-seed:v1:$context';

/// Abre la semilla y comprueba que genera la clave pública registrada.
PqKeys openPqSeed(Uint8List blob, Uint8List key, String context, Uint8List expectedPublicKey) {
  final seed = aeadDecrypt(blob, key, pqSeedAad(context));
  final publicKey = pqPublicKey(seed);
  if (!bytesEqual(publicKey, expectedPublicKey)) {
    throw const CryptoException('La semilla poscuántica no corresponde a la clave pública registrada');
  }
  return PqKeys(seed: seed, publicKey: publicKey);
}
