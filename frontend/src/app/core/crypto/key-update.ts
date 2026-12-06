import type { Identity } from './identity';
import type { KdfParams } from './kdf';
import { getSodium } from './sodium';

export interface KeyUpdateFields {
  encryptedPrivateKeys?: Uint8Array;
  kdfSalt?: Uint8Array;
  kdfParams?: KdfParams;
  recoveryEncryptedKeys?: Uint8Array;
  recoveryKdfSalt?: Uint8Array;
  pqPublicKey?: Uint8Array;
  pqPublicKeySignature?: Uint8Array;
  pqEncryptedSeed?: Uint8Array;
  pqRecoveryEncryptedSeed?: Uint8Array;
}

const PQ_FIELDS = ['pqPublicKey', 'pqPublicKeySignature', 'pqEncryptedSeed', 'pqRecoveryEncryptedSeed'] as const;

function lengthPrefixed(bytes: Uint8Array): Uint8Array {
  const out = new Uint8Array(4 + bytes.length);
  new DataView(out.buffer).setUint32(0, bytes.length, false);
  out.set(bytes, 4);
  return out;
}

function concat(parts: Uint8Array[]): Uint8Array {
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let offset = 0;
  for (const p of parts) {
    out.set(p, offset);
    offset += p.length;
  }
  return out;
}

/** Copia a un Uint8Array propio (en jsdom, TextEncoder devuelve uno de otro realm). */
const utf8 = (text: string) => Uint8Array.from(new TextEncoder().encode(text));

/**
 * Mensaje firmado para reemplazar las claves privadas cifradas. Con algún campo poscuántico: prefijo
 * v2 y cuatro campos más en el hash; sin ellos, idéntico al v1.
 * DEBE coincidir byte a byte con backend/src/users/key-update-signature.ts.
 */
export async function keyUpdateSignedMessage(userId: string, keyVersion: number, f: KeyUpdateFields): Promise<Uint8Array> {
  const s = await getSodium();
  const empty = new Uint8Array(0);
  const params = f.kdfParams ? utf8(`${f.kdfParams.alg}:${f.kdfParams.opsLimit}:${f.kdfParams.memLimit}`) : empty;
  const pq = PQ_FIELDS.some((k) => f[k] !== undefined);
  const digest = s.crypto_hash_sha256(
    concat([
      lengthPrefixed(f.encryptedPrivateKeys ?? empty),
      lengthPrefixed(f.kdfSalt ?? empty),
      lengthPrefixed(params),
      lengthPrefixed(f.recoveryEncryptedKeys ?? empty),
      lengthPrefixed(f.recoveryKdfSalt ?? empty),
      ...(pq ? PQ_FIELDS.map((k) => lengthPrefixed(f[k] ?? empty)) : []),
    ]),
  );
  return concat([utf8(`finanzas:update-keys:${pq ? 'v2' : 'v1'}:${userId}:${keyVersion}:`), digest]);
}

export async function signKeyUpdate(identity: Identity, userId: string, keyVersion: number, f: KeyUpdateFields) {
  const s = await getSodium();
  return s.crypto_sign_detached(await keyUpdateSignedMessage(userId, keyVersion, f), identity.signSecretKey);
}
