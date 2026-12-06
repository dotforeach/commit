import { createPublicKey, verify } from 'node:crypto';

/**
 * Mensaje que firma quien envuelve la clave de un hogar para un miembro.
 * DEBE coincidir byte a byte con frontend/src/app/core/crypto/member-key.ts.
 */
export function memberKeySignedMessage(
  householdId: string,
  version: number,
  userId: string,
  wrappedKey: Uint8Array,
): Buffer {
  const prefix = Buffer.from(`finanzas:member-key:v1:${householdId}:${version}:${userId}:`, 'utf8');
  return Buffer.concat([prefix, wrappedKey]);
}

/**
 * Igual que el anterior, para el envoltorio poscuántico (X-Wing). Prefijo v2: una firma de un
 * formato nunca vale para el otro.
 * DEBE coincidir byte a byte con frontend/src/app/core/crypto/member-key.ts.
 */
export function memberKeyPqSignedMessage(householdId: string, version: number, userId: string, wrappedKeyPq: Uint8Array): Buffer {
  const prefix = Buffer.from(`finanzas:member-key:v2:${householdId}:${version}:${userId}:`, 'utf8');
  return Buffer.concat([prefix, wrappedKeyPq]);
}

/**
 * Mensaje que la persona firma con su Ed25519 para publicar su clave X-Wing.
 * DEBE coincidir byte a byte con frontend/src/app/core/crypto/pq.ts.
 */
export function pqKeySignedMessage(userId: string, keyVersion: number, publicKey: Uint8Array): Buffer {
  return Buffer.concat([Buffer.from(`finanzas:pq-key:v1:${userId}:${keyVersion}:`, 'utf8'), publicKey]);
}

/**
 * Firma de cada copia de la clave de una conversación privada (quien la abre, la otra persona).
 * DEBE coincidir byte a byte con frontend/src/app/core/crypto/direct-key.ts.
 */
export function directKeySignedMessage(householdId: string, userId: string, peerId: string, wrappedKeyPq: Uint8Array): Buffer {
  return Buffer.concat([Buffer.from(`finanzas:direct-key:v1:${householdId}:${userId}:${peerId}:`, 'utf8'), wrappedKeyPq]);
}

/** Verifica una firma Ed25519 con una clave pública cruda de 32 bytes. */
export function verifyEd25519(rawPublicKey: Uint8Array, message: Uint8Array, signature: Uint8Array) {
  const key = createPublicKey({
    key: { kty: 'OKP', crv: 'Ed25519', x: Buffer.from(rawPublicKey).toString('base64url') },
    format: 'jwk',
  });
  return verify(null, message, key, signature);
}
