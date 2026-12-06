import type { Identity } from './identity';
import { pqOpen, pqSeal } from './pq';
import { getSodium } from './sodium';

/**
 * Mensaje firmado al envolver la clave de un hogar para un miembro.
 * DEBE coincidir byte a byte con backend/src/auth/member-key-signature.ts.
 */
export function memberKeySignedMessage(householdId: string, version: number, userId: string, wrappedKey: Uint8Array) {
  const prefix = new TextEncoder().encode(`finanzas:member-key:v1:${householdId}:${version}:${userId}:`);
  const out = new Uint8Array(prefix.length + wrappedKey.length);
  out.set(prefix, 0);
  out.set(wrappedKey, prefix.length);
  return out;
}

/**
 * Mensaje firmado del envoltorio poscuántico (prefijo v2: una firma nunca vale para el otro formato).
 * DEBE coincidir byte a byte con backend/src/auth/member-key-signature.ts.
 */
export function memberKeyPqSignedMessage(householdId: string, version: number, userId: string, wrappedKeyPq: Uint8Array) {
  const prefix = new TextEncoder().encode(`finanzas:member-key:v2:${householdId}:${version}:${userId}:`);
  const out = new Uint8Array(prefix.length + wrappedKeyPq.length);
  out.set(prefix, 0);
  out.set(wrappedKeyPq, prefix.length);
  return out;
}

/** AAD del sobre X-Wing: ata la clave a su hogar, versión y destinatario. */
const pqWrapAad = (householdId: string, version: number, userId: string) => `finanzas:member-key:v2:${householdId}:${version}:${userId}`;

/** Envuelve la clave del hogar con X-Wing (poscuántico) para un miembro y firma el resultado. */
export async function wrapHouseholdKeyPq(args: {
  householdKey: Uint8Array;
  householdId: string;
  version: number;
  recipientUserId: string;
  recipientPqPublicKey: Uint8Array;
  signer: Identity;
}): Promise<{ wrappedKeyPq: Uint8Array; signaturePq: Uint8Array }> {
  const s = await getSodium();
  const wrappedKeyPq = await pqSeal(args.householdKey, args.recipientPqPublicKey, pqWrapAad(args.householdId, args.version, args.recipientUserId));
  const message = memberKeyPqSignedMessage(args.householdId, args.version, args.recipientUserId, wrappedKeyPq);
  return { wrappedKeyPq, signaturePq: s.crypto_sign_detached(message, args.signer.signSecretKey) };
}

/** Verifica quién envolvió (firma v2) y abre con la semilla X-Wing del usuario. */
export async function unwrapHouseholdKeyPq(args: {
  wrappedKeyPq: Uint8Array;
  signaturePq: Uint8Array;
  householdId: string;
  version: number;
  userId: string;
  signerPublicKey: Uint8Array;
  identity: Identity;
}): Promise<Uint8Array> {
  if (!args.identity.pq) throw new Error('Sin clave poscuántica');
  const s = await getSodium();
  const message = memberKeyPqSignedMessage(args.householdId, args.version, args.userId, args.wrappedKeyPq);
  if (!s.crypto_sign_verify_detached(args.signaturePq, message, args.signerPublicKey)) {
    throw new Error('La firma de la clave del hogar no es válida');
  }
  return pqOpen(args.wrappedKeyPq, args.identity.pq.seed, pqWrapAad(args.householdId, args.version, args.userId));
}

export async function generateHouseholdKey(): Promise<Uint8Array> {
  return (await getSodium()).crypto_aead_xchacha20poly1305_ietf_keygen();
}

/** Envuelve (sealed box) la clave del hogar para un miembro y firma el resultado. */
export async function wrapHouseholdKey(args: {
  householdKey: Uint8Array;
  householdId: string;
  version: number;
  recipientUserId: string;
  recipientPublicKey: Uint8Array;
  signer: Identity;
}): Promise<{ wrappedKey: Uint8Array; signature: Uint8Array }> {
  const s = await getSodium();
  const wrappedKey = s.crypto_box_seal(args.householdKey, args.recipientPublicKey);
  const message = memberKeySignedMessage(args.householdId, args.version, args.recipientUserId, wrappedKey);
  return { wrappedKey, signature: s.crypto_sign_detached(message, args.signer.signSecretKey) };
}

/** Verifica quién envolvió la clave y la abre con la identidad del usuario. */
export async function unwrapHouseholdKey(args: {
  wrappedKey: Uint8Array;
  signature: Uint8Array;
  householdId: string;
  version: number;
  userId: string;
  signerPublicKey: Uint8Array;
  identity: Identity;
}): Promise<Uint8Array> {
  const s = await getSodium();
  const message = memberKeySignedMessage(args.householdId, args.version, args.userId, args.wrappedKey);
  if (!s.crypto_sign_verify_detached(args.signature, message, args.signerPublicKey)) {
    throw new Error('La firma de la clave del hogar no es válida');
  }
  return s.crypto_box_seal_open(args.wrappedKey, args.identity.boxPublicKey, args.identity.boxSecretKey);
}
