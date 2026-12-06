import { keyUpdateSignedMessage } from './key-update-signature.js';

/** Vector compartido con frontend/src/app/core/crypto/key-update.spec.ts: si cambia uno, cambia el otro. */
export const KEY_UPDATE_VECTOR = {
  userId: '0190f3a4-0000-7000-8000-000000000001',
  keyVersion: 1,
  encryptedPrivateKeys: Uint8Array.from({ length: 41 }, (_, i) => i),
  kdfSalt: Uint8Array.from({ length: 16 }, (_, i) => 255 - i),
  kdfParams: { alg: 'argon2id13', opsLimit: 3, memLimit: 134217728 },
};

describe('keyUpdateSignedMessage', () => {
  it('coincide con el vector compartido con el frontend', () => {
    const { userId, keyVersion, ...fields } = KEY_UPDATE_VECTOR;
    const hex = keyUpdateSignedMessage(userId, keyVersion, fields).toString('hex');
    expect(hex).toMatchInlineSnapshot(`"66696e616e7a61733a7570646174652d6b6579733a76313a30313930663361342d303030302d373030302d383030302d3030303030303030303030313a313ad101b63a7abc16a534fd35e7676988267c3aa1ccb5f45dc4906ab554c0f279c8"`);
  });
});

/** Con campos poscuánticos: prefijo v2 y cuatro campos más. Compartido con el frontend. */
export const KEY_UPDATE_PQ_VECTOR = {
  userId: '0190f3a4-0000-7000-8000-000000000001',
  keyVersion: 1,
  pqPublicKey: Uint8Array.from({ length: 1216 }, (_, i) => i % 251),
  pqPublicKeySignature: Uint8Array.from({ length: 64 }, (_, i) => 64 - i),
  pqEncryptedSeed: Uint8Array.from({ length: 73 }, (_, i) => (i * 7) % 256),
};

describe('keyUpdateSignedMessage v2 (poscuántico)', () => {
  it('coincide con el vector compartido con el frontend', () => {
    const { userId, keyVersion, ...fields } = KEY_UPDATE_PQ_VECTOR;
    const hex = keyUpdateSignedMessage(userId, keyVersion, fields).toString('hex');
    expect(hex.startsWith(Buffer.from('finanzas:update-keys:v2:').toString('hex'))).toBe(true);
    expect(hex).toMatchInlineSnapshot(`"66696e616e7a61733a7570646174652d6b6579733a76323a30313930663361342d303030302d373030302d383030302d3030303030303030303030313a313acb9673672636d18fefba4414e8a4aa5b91b9770207cdd286bbdb2b4088d36475"`);
  });

  it('sin campos poscuánticos es idéntico al v1', () => {
    const { userId, keyVersion, ...fields } = KEY_UPDATE_VECTOR;
    expect(keyUpdateSignedMessage(userId, keyVersion, { ...fields, pqPublicKey: undefined }).toString('hex')).toBe(keyUpdateSignedMessage(userId, keyVersion, fields).toString('hex'));
  });
});
