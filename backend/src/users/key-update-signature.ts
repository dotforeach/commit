import { createHash } from 'node:crypto';

/** Campo con prefijo de largo (4 bytes big-endian): evita ambigüedades al concatenar. */
function lengthPrefixed(bytes: Uint8Array): Buffer {
  const len = Buffer.alloc(4);
  len.writeUInt32BE(bytes.length);
  return Buffer.concat([len, bytes]);
}

export interface KeyUpdateFields {
  encryptedPrivateKeys?: Uint8Array;
  kdfSalt?: Uint8Array;
  kdfParams?: { alg: string; opsLimit: number; memLimit: number };
  recoveryEncryptedKeys?: Uint8Array;
  recoveryKdfSalt?: Uint8Array;
  pqPublicKey?: Uint8Array;
  pqPublicKeySignature?: Uint8Array;
  pqEncryptedSeed?: Uint8Array;
  pqRecoveryEncryptedSeed?: Uint8Array;
}

const PQ_FIELDS = ['pqPublicKey', 'pqPublicKeySignature', 'pqEncryptedSeed', 'pqRecoveryEncryptedSeed'] as const;

/**
 * Mensaje que el usuario firma (Ed25519) para reemplazar sus claves privadas cifradas.
 * DEBE coincidir byte a byte con frontend/src/app/core/crypto/key-update.ts.
 *   "finanzas:update-keys:v1:<userId>:<keyVersion>:" ‖ SHA-256(campos con prefijo de largo)
 * Un campo ausente cuenta como vacío (largo 0). Con algún campo poscuántico, el prefijo es v2 y
 * el hash incluye además pqPublicKey, pqPublicKeySignature, pqEncryptedSeed y pqRecoveryEncryptedSeed.
 * Sin ellos, el mensaje es idéntico al v1 (clientes que todavía no migraron).
 */
export function keyUpdateSignedMessage(userId: string, keyVersion: number, fields: KeyUpdateFields): Buffer {
  const empty = new Uint8Array(0);
  const params = fields.kdfParams
    ? Buffer.from(`${fields.kdfParams.alg}:${fields.kdfParams.opsLimit}:${fields.kdfParams.memLimit}`, 'utf8')
    : empty;
  const pq = PQ_FIELDS.some((f) => fields[f] !== undefined);
  const hash = createHash('sha256')
    .update(lengthPrefixed(fields.encryptedPrivateKeys ?? empty))
    .update(lengthPrefixed(fields.kdfSalt ?? empty))
    .update(lengthPrefixed(params))
    .update(lengthPrefixed(fields.recoveryEncryptedKeys ?? empty))
    .update(lengthPrefixed(fields.recoveryKdfSalt ?? empty));
  if (pq) for (const f of PQ_FIELDS) hash.update(lengthPrefixed(fields[f] ?? empty));
  return Buffer.concat([Buffer.from(`finanzas:update-keys:${pq ? 'v2' : 'v1'}:${userId}:${keyVersion}:`, 'utf8'), hash.digest()]);
}
