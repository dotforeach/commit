import 'dart:typed_data';

import 'package:cipherlib/cipherlib.dart';

import 'aead.dart';
import 'b64.dart';
import 'identity.dart';
import 'pq.dart';

/// Clave de una conversación privada (32 bytes al azar), envuelta con X-Wing para cada persona y
/// firmada por quien la creó. Idéntico a `direct-key.ts` y a backend/src/auth/member-key-signature.ts.
Uint8List directKeySignedMessage(String householdId, String userId, String peerId, Uint8List wrappedKeyPq) =>
    concatBytes([utf8Bytes('finanzas:direct-key:v1:$householdId:$userId:$peerId:'), wrappedKeyPq]);

String _aad(String householdId, String userId, String peerId) => 'finanzas:direct-key:v1:$householdId:$userId:$peerId';

/// Envuelve la clave para [userId] (que la abrirá), firmada por quien la crea.
({Uint8List wrappedKeyPq, Uint8List signaturePq}) wrapDirectKey({
  required Uint8List key,
  required String householdId,
  required String userId,
  required String peerId,
  required Uint8List recipientPqPublicKey,
  required Identity signer,
}) {
  final wrapped = pqSeal(key, recipientPqPublicKey, _aad(householdId, userId, peerId));
  final sig = const Ed25519().sign(signer.signSecretKey, directKeySignedMessage(householdId, userId, peerId, wrapped));
  return (wrappedKeyPq: wrapped, signaturePq: Uint8List.fromList(sig));
}

/// Verifica la firma de quien la creó (yo o la otra persona) y abre mi copia.
Uint8List openDirectKey({
  required Uint8List wrappedKeyPq,
  required Uint8List signaturePq,
  required String householdId,
  required String userId,
  required String peerId,
  required Uint8List signerPublicKey,
  required Identity identity,
}) {
  final pq = identity.pq;
  if (pq == null) throw const CryptoException('Sin clave poscuántica');
  if (!const Ed25519().verify(signerPublicKey, directKeySignedMessage(householdId, userId, peerId, wrappedKeyPq), signaturePq)) {
    throw const CryptoException('La firma de la clave de la conversación no es válida');
  }
  return pqOpen(wrappedKeyPq, pq.seed, _aad(householdId, userId, peerId));
}
