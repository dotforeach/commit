import { aeadDecrypt, aeadEncrypt } from './aead';
import type { Identity } from './identity';
import { getSodium } from './sodium';

/**
 * Cifrado poscuántico híbrido: X-Wing (X25519 + ML-KEM-768, draft-connolly-cfrg-xwing-kem),
 * implementado por @noble/post-quantum. Para abrir algo sellado así hay que romper X25519 Y
 * ML-KEM-768: si ML-KEM tuviera una falla, quedamos como hoy; si llega una computadora cuántica,
 * ML-KEM sigue protegiendo.
 *
 * Cada persona tiene un par X-Wing propio que sale de una semilla aleatoria de 32 bytes (nunca
 * derivada de sus claves X25519/Ed25519: quien rompiera esas obtendría también esta). La clave
 * pública va firmada con su Ed25519, así la huella de seguridad no cambia.
 */
type XWing = typeof import('@noble/post-quantum/hybrid.js').ml_kem768_x25519;

let xwingPromise: Promise<XWing> | null = null;
/** Se carga de forma diferida, como libsodium. */
function getXWing(): Promise<XWing> {
  xwingPromise ??= import('@noble/post-quantum/hybrid.js').then((m) => m.ml_kem768_x25519);
  return xwingPromise;
}

export const PQ_SEED_BYTES = 32;
export const PQ_PUBLIC_KEY_BYTES = 1216;
export const PQ_CIPHERTEXT_BYTES = 1120;
/** Primer byte de un sobre poscuántico: X-Wing ‖ AEAD. */
const PQ_FORMAT = 0x02;

export interface PqKeys {
  /** Clave secreta X-Wing: la semilla de 32 bytes. */
  seed: Uint8Array;
  publicKey: Uint8Array;
}

export async function generatePqKeys(): Promise<PqKeys> {
  const s = await getSodium();
  const seed = s.randombytes_buf(PQ_SEED_BYTES);
  return { seed, publicKey: await pqPublicKey(seed) };
}

export async function pqPublicKey(seed: Uint8Array): Promise<Uint8Array> {
  if (seed.length !== PQ_SEED_BYTES) throw new Error('Semilla poscuántica inválida');
  return (await getXWing()).keygen(seed).publicKey;
}

/**
 * Sella un dato para quien tenga la clave pública: formato(1) ‖ ct X-Wing(1120) ‖ AEAD.
 * El secreto compartido (32 bytes, ya pasado por SHA3-256) es la clave XChaCha20-Poly1305;
 * el AAD ata el sobre a su uso (hogar, versión, destinatario…).
 */
export async function pqSeal(plaintext: Uint8Array, recipientPublicKey: Uint8Array, aad: string): Promise<Uint8Array> {
  if (recipientPublicKey.length !== PQ_PUBLIC_KEY_BYTES) throw new Error('Clave pública poscuántica inválida');
  const { cipherText, sharedSecret } = (await getXWing()).encapsulate(recipientPublicKey);
  try {
    const sealed = await aeadEncrypt(plaintext, sharedSecret, aad);
    const out = new Uint8Array(1 + cipherText.length + sealed.length);
    out[0] = PQ_FORMAT;
    out.set(cipherText, 1);
    out.set(sealed, 1 + cipherText.length);
    return out;
  } finally {
    (await getSodium()).memzero(sharedSecret);
  }
}

/** Lanza si la semilla no corresponde, el sobre fue alterado o el AAD no coincide. */
export async function pqOpen(blob: Uint8Array, seed: Uint8Array, aad: string): Promise<Uint8Array> {
  if (blob[0] !== PQ_FORMAT || blob.length < 1 + PQ_CIPHERTEXT_BYTES + 1) throw new Error('Formato poscuántico desconocido');
  const cipherText = blob.subarray(1, 1 + PQ_CIPHERTEXT_BYTES);
  const sharedSecret = (await getXWing()).decapsulate(cipherText, seed);
  try {
    return await aeadDecrypt(blob.subarray(1 + PQ_CIPHERTEXT_BYTES), sharedSecret, aad);
  } finally {
    (await getSodium()).memzero(sharedSecret);
  }
}

/**
 * Mensaje que la persona firma con su Ed25519 para publicar su clave X-Wing.
 * DEBE coincidir byte a byte con backend/src/users/pq-key-signature.ts.
 */
export function pqKeySignedMessage(userId: string, keyVersion: number, publicKey: Uint8Array): Uint8Array {
  const prefix = new TextEncoder().encode(`finanzas:pq-key:v1:${userId}:${keyVersion}:`);
  const out = new Uint8Array(prefix.length + publicKey.length);
  out.set(prefix, 0);
  out.set(publicKey, prefix.length);
  return out;
}

export async function signPqPublicKey(identity: Identity, userId: string, keyVersion: number, publicKey: Uint8Array): Promise<Uint8Array> {
  const s = await getSodium();
  return s.crypto_sign_detached(pqKeySignedMessage(userId, keyVersion, publicKey), identity.signSecretKey);
}

/** La clave X-Wing de alguien solo se usa si la firmó su Ed25519 (la de la huella). */
export async function verifyPqPublicKey(args: {
  userId: string;
  keyVersion: number;
  publicKey: Uint8Array;
  signature: Uint8Array;
  signPublicKey: Uint8Array;
}): Promise<boolean> {
  if (args.publicKey.length !== PQ_PUBLIC_KEY_BYTES) return false;
  const s = await getSodium();
  return s.crypto_sign_verify_detached(args.signature, pqKeySignedMessage(args.userId, args.keyVersion, args.publicKey), args.signPublicKey);
}

/** AAD del sello de la semilla con la clave de descifrado o con la frase. */
export const pqSeedAad = (context: 'passphrase' | 'recovery') => `finanzas:pq-seed:v1:${context}`;

export async function sealPqSeed(seed: Uint8Array, key: Uint8Array, context: 'passphrase' | 'recovery'): Promise<Uint8Array> {
  return aeadEncrypt(seed, key, pqSeedAad(context));
}

/** Abre la semilla y comprueba que genera la clave pública registrada. */
export async function openPqSeed(blob: Uint8Array, key: Uint8Array, context: 'passphrase' | 'recovery', expectedPublicKey: Uint8Array): Promise<PqKeys> {
  const seed = await aeadDecrypt(blob, key, pqSeedAad(context));
  const publicKey = await pqPublicKey(seed);
  const s = await getSodium();
  if (!s.memcmp(publicKey, expectedPublicKey)) {
    s.memzero(seed);
    throw new Error('La semilla poscuántica no corresponde a la clave pública registrada');
  }
  return { seed, publicKey };
}
