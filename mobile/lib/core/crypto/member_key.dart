import 'dart:typed_data';

import 'package:cipherlib/cipherlib.dart';

import 'aead.dart';
import 'b64.dart';
import 'identity.dart';
import 'pq.dart';
import 'sealed_box.dart';

/// Mensaje firmado al envolver la clave de un hogar (clásico). Idéntico a backend/src/auth/member-key-signature.ts.
Uint8List memberKeySignedMessage(String householdId, int version, String userId, Uint8List wrappedKey) =>
    concatBytes([utf8Bytes('finanzas:member-key:v1:$householdId:$version:$userId:'), wrappedKey]);

/// Mensaje firmado del envoltorio poscuántico (prefijo v2).
Uint8List memberKeyPqSignedMessage(String householdId, int version, String userId, Uint8List wrappedKeyPq) =>
    concatBytes([utf8Bytes('finanzas:member-key:v2:$householdId:$version:$userId:'), wrappedKeyPq]);

String _pqWrapAad(String householdId, int version, String userId) =>
    'finanzas:member-key:v2:$householdId:$version:$userId';

/// Verifica quién envolvió (firma v2) y abre con la semilla X-Wing del usuario.
Uint8List unwrapHouseholdKeyPq({
  required Uint8List wrappedKeyPq,
  required Uint8List signaturePq,
  required String householdId,
  required int version,
  required String userId,
  required Uint8List signerPublicKey,
  required Identity identity,
}) {
  final pq = identity.pq;
  if (pq == null) throw const CryptoException('Sin clave poscuántica');
  final message = memberKeyPqSignedMessage(householdId, version, userId, wrappedKeyPq);
  if (!const Ed25519().verify(signerPublicKey, message, signaturePq)) {
    throw const CryptoException('La firma de la clave del hogar no es válida');
  }
  return pqOpen(wrappedKeyPq, pq.seed, _pqWrapAad(householdId, version, userId));
}

/// Verifica quién envolvió la clave y la abre con la identidad del usuario (formato clásico).
Uint8List unwrapHouseholdKey({
  required Uint8List wrappedKey,
  required Uint8List signature,
  required String householdId,
  required int version,
  required String userId,
  required Uint8List signerPublicKey,
  required Identity identity,
}) {
  final message = memberKeySignedMessage(householdId, version, userId, wrappedKey);
  if (!const Ed25519().verify(signerPublicKey, message, signature)) {
    throw const CryptoException('La firma de la clave del hogar no es válida');
  }
  return boxSealOpen(wrappedKey, identity.boxPublicKey, identity.boxSecretKey);
}

/// Envuelve (sealed box) la clave del hogar para un miembro y firma el resultado.
({Uint8List wrappedKey, Uint8List signature}) wrapHouseholdKey({
  required Uint8List householdKey,
  required String householdId,
  required int version,
  required String recipientUserId,
  required Uint8List recipientPublicKey,
  required Identity signer,
}) {
  final wrapped = boxSeal(householdKey, recipientPublicKey);
  final message = memberKeySignedMessage(householdId, version, recipientUserId, wrapped);
  return (wrappedKey: wrapped, signature: Uint8List.fromList(const Ed25519().sign(signer.signSecretKey, message)));
}

/// Envuelve la clave del hogar con X-Wing (poscuántico) para un miembro y firma el resultado.
({Uint8List wrappedKeyPq, Uint8List signaturePq}) wrapHouseholdKeyPq({
  required Uint8List householdKey,
  required String householdId,
  required int version,
  required String recipientUserId,
  required Uint8List recipientPqPublicKey,
  required Identity signer,
}) {
  final wrapped = pqSeal(householdKey, recipientPqPublicKey, _pqWrapAad(householdId, version, recipientUserId));
  final message = memberKeyPqSignedMessage(householdId, version, recipientUserId, wrapped);
  return (wrappedKeyPq: wrapped, signaturePq: Uint8List.fromList(const Ed25519().sign(signer.signSecretKey, message)));
}
