import { ml_kem768_x25519 } from '@noble/post-quantum/hybrid.js';
import { randomBytes } from 'node:crypto';
import { pqOpenForTests, pqSeal } from './pq-seal.js';

describe('pqSeal (servidor)', () => {
  it('sella para la clave X-Wing; solo esa semilla y ese AAD lo abren', async () => {
    const seed = randomBytes(32);
    const { publicKey } = ml_kem768_x25519.keygen(seed);
    const blob = await pqSeal(Buffer.from('{"total":"12.50"}'), publicKey, 'finanzas:receipt:v1:u1');
    expect(blob[0]).toBe(0x02);
    expect(blob.length).toBe(1 + 1120 + 1 + 24 + 17 + 16);
    expect(Buffer.from(await pqOpenForTests(blob, seed, 'finanzas:receipt:v1:u1')).toString()).toBe('{"total":"12.50"}');
    await expect(pqOpenForTests(blob, seed, 'finanzas:receipt:v1:u2')).rejects.toThrow();
    await expect(pqOpenForTests(blob, randomBytes(32), 'finanzas:receipt:v1:u1')).rejects.toThrow();
  });
});
