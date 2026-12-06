import { keyUpdateSignedMessage } from './key-update';
import { getSodium } from './sodium';

// Mismo vector que backend/src/users/key-update-signature.spec.ts.
const VECTOR = {
  userId: '0190f3a4-0000-7000-8000-000000000001',
  keyVersion: 1,
  encryptedPrivateKeys: Uint8Array.from({ length: 41 }, (_, i) => i),
  kdfSalt: Uint8Array.from({ length: 16 }, (_, i) => 255 - i),
  kdfParams: { alg: 'argon2id13' as const, opsLimit: 3, memLimit: 134217728 },
};
const EXPECTED_HEX =
  '66696e616e7a61733a7570646174652d6b6579733a76313a30313930663361342d303030302d373030302d383030302d3030303030303030303030313a313ad101b63a7abc16a534fd35e7676988267c3aa1ccb5f45dc4906ab554c0f279c8';

describe('keyUpdateSignedMessage', () => {
  it('coincide byte a byte con el backend', async () => {
    const { userId, keyVersion, ...fields } = VECTOR;
    const s = await getSodium();
    expect(s.to_hex(await keyUpdateSignedMessage(userId, keyVersion, fields))).toBe(EXPECTED_HEX);
  });
});

/** Igual que KEY_UPDATE_PQ_VECTOR en backend/src/users/key-update-signature.spec.ts. */
describe('keyUpdateSignedMessage v2 (poscuántico)', () => {
  it('coincide byte a byte con el backend', async () => {
    const s = await getSodium();
    const fields = {
      pqPublicKey: Uint8Array.from({ length: 1216 }, (_, i) => i % 251),
      pqPublicKeySignature: Uint8Array.from({ length: 64 }, (_, i) => 64 - i),
      pqEncryptedSeed: Uint8Array.from({ length: 73 }, (_, i) => (i * 7) % 256),
    };
    expect(s.to_hex(await keyUpdateSignedMessage('0190f3a4-0000-7000-8000-000000000001', 1, fields))).toBe('66696e616e7a61733a7570646174652d6b6579733a76323a30313930663361342d303030302d373030302d383030302d3030303030303030303030313a313acb9673672636d18fefba4414e8a4aa5b91b9770207cdd286bbdb2b4088d36475');
  });
});
