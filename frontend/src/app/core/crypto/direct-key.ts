import type { Identity } from './identity';
import { pqOpen, pqSeal } from './pq';
import { getSodium } from './sodium';

/**
 * Clave de una conversación privada (32 bytes al azar), envuelta con X-Wing para cada persona y
 * firmada por quien la creó. Reemplaza a crypto_box (X25519 estático) en los mensajes nuevos.
 */

/**
 * Mensaje firmado de cada copia: hogar, quien la abre, la otra persona.
 * DEBE coincidir byte a byte con backend/src/auth/member-key-signature.ts.
 */
export function directKeySignedMessage(householdId: string, userId: string, peerId: string, wrappedKeyPq: Uint8Array): Uint8Array {
  const prefix = new TextEncoder().encode(`finanzas:direct-key:v1:${householdId}:${userId}:${peerId}:`);
  const out = new Uint8Array(prefix.length + wrappedKeyPq.length);
  out.set(prefix, 0);
  out.set(wrappedKeyPq, prefix.length);
  return out;
}

const aad = (householdId: string, userId: string, peerId: string) => `finanzas:direct-key:v1:${householdId}:${userId}:${peerId}`;

/** Envuelve la clave para `userId` (que la abrirá), firmada por quien la crea. */
export async function wrapDirectKey(args: { key: Uint8Array; householdId: string; userId: string; peerId: string; recipientPqPublicKey: Uint8Array; signer: Identity }) {
  const s = await getSodium();
  const wrappedKeyPq = await pqSeal(args.key, args.recipientPqPublicKey, aad(args.householdId, args.userId, args.peerId));
  return { wrappedKeyPq, signaturePq: s.crypto_sign_detached(directKeySignedMessage(args.householdId, args.userId, args.peerId, wrappedKeyPq), args.signer.signSecretKey) };
}

/** Verifica la firma de quien la creó (yo o la otra persona) y abre mi copia. */
export async function openDirectKey(args: {
  wrappedKeyPq: Uint8Array;
  signaturePq: Uint8Array;
  householdId: string;
  userId: string;
  peerId: string;
  signerPublicKey: Uint8Array;
  identity: Identity;
}): Promise<Uint8Array> {
  if (!args.identity.pq) throw new Error('Sin clave poscuántica');
  const s = await getSodium();
  if (!s.crypto_sign_verify_detached(args.signaturePq, directKeySignedMessage(args.householdId, args.userId, args.peerId, args.wrappedKeyPq), args.signerPublicKey)) {
    throw new Error('La firma de la clave de la conversación no es válida');
  }
  return pqOpen(args.wrappedKeyPq, args.identity.pq.seed, aad(args.householdId, args.userId, args.peerId));
}
