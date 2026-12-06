import { ml_kem768_x25519 } from '@noble/post-quantum/hybrid.js';
import { generateIdentity } from './identity';
import {
  generatePqKeys,
  openPqSeed,
  pqOpen,
  pqPublicKey,
  pqSeal,
  sealPqSeed,
  signPqPublicKey,
  verifyPqPublicKey,
  PQ_CIPHERTEXT_BYTES,
  PQ_PUBLIC_KEY_BYTES,
} from './pq';
import { getSodium } from './sodium';

const hex = (s: string) => Uint8Array.from(s.match(/../g)!.map((b) => parseInt(b, 16)));
const toHex = (b: Uint8Array) => Array.from(b, (x) => x.toString(16).padStart(2, '0')).join('');
const utf8 = (t: string) => Uint8Array.from(new TextEncoder().encode(t));

/** Vectores del Apéndice C de draft-connolly-cfrg-xwing-kem-11 (pk y ct: inicio y final). */
const VECTORS = [
  {
    seed: '7f9c2ba4e88f827d616045507605853ed73b8093f6efbc88eb1a6eacfa66ef26',
    eseed: '3cb1eea988004b93103cfb0aeefd2a686e01fa4a58e8a3639ca8a1e3f9ae57e235b8cc873c23dc62b8d260169afa2f75ab916a58d974918835d25e6a435085b2',
    ss: 'd2df0522128f09dd8e2c92b1e905c793d8f57a54c3da25861f10bf4ca613e384',
    pk: ['e2236b35a8c24b39b10aa1323a96a919', '23593d4ba32d9abac8cd049040ef6534'],
    ct: ['b83aa828d4d62b9a83ceffe1d3d3bb1e', 'b97e63e0e41d354274a079d3e6fb2e15'],
  },
  {
    seed: 'badfd6dfaac359a5efbb7bcc4b59d538df9a04302e10c8bc1cbf1a0b3a5120ea',
    eseed: '17cda7cfad765f5623474d368ccca8af0007cd9f5e4c849f167a580b14aabdefaee7eef47cb0fca9767be1fda69419dfb927e9df07348b196691abaeb580b32d',
    ss: 'f2e86241c64d60f6649fbc6c5b7d17180b780a3f34355e64a85749949c45f150',
  },
];

describe('X-Wing (vectores oficiales)', () => {
  for (const [i, v] of VECTORS.entries()) {
    it(`vector ${i + 1}: clave pública, texto cifrado y secreto compartido`, async () => {
      const publicKey = await pqPublicKey(hex(v.seed));
      expect(publicKey).toHaveLength(PQ_PUBLIC_KEY_BYTES);
      const { cipherText, sharedSecret } = ml_kem768_x25519.encapsulate(publicKey, hex(v.eseed));
      expect(toHex(sharedSecret)).toBe(v.ss);
      expect(toHex(ml_kem768_x25519.decapsulate(cipherText, hex(v.seed)))).toBe(v.ss);
      if (v.pk && v.ct) {
        expect([toHex(publicKey).slice(0, 32), toHex(publicKey).slice(-32)]).toEqual(v.pk);
        expect([toHex(cipherText).slice(0, 32), toHex(cipherText).slice(-32)]).toEqual(v.ct);
      }
    });
  }
});

describe('sobre poscuántico', () => {
  it('ida y vuelta, con el tamaño esperado', async () => {
    const keys = await generatePqKeys();
    const secret = utf8('clave del hogar de 32 bytes......');
    const blob = await pqSeal(secret, keys.publicKey, 'finanzas:test');
    expect(blob[0]).toBe(0x02);
    expect(blob.length).toBe(1 + PQ_CIPHERTEXT_BYTES + 1 + 24 + secret.length + 16);
    expect(await pqOpen(blob, keys.seed, 'finanzas:test')).toEqual(secret);
  });

  it('cada sello es distinto aunque el dato sea el mismo', async () => {
    const keys = await generatePqKeys();
    const a = await pqSeal(utf8('x'), keys.publicKey, 'aad');
    const b = await pqSeal(utf8('x'), keys.publicKey, 'aad');
    expect(toHex(a)).not.toBe(toHex(b));
  });

  it('no abre con otra semilla, otro AAD ni si se altera el sobre', async () => {
    const keys = await generatePqKeys();
    const other = await generatePqKeys();
    const blob = await pqSeal(utf8('secreto'), keys.publicKey, 'hogar:1');
    await expect(pqOpen(blob, other.seed, 'hogar:1')).rejects.toThrow();
    await expect(pqOpen(blob, keys.seed, 'hogar:2')).rejects.toThrow();
    for (const pos of [5, 1 + PQ_CIPHERTEXT_BYTES + 3, blob.length - 1]) {
      const tampered = blob.slice();
      tampered[pos] ^= 1;
      await expect(pqOpen(tampered, keys.seed, 'hogar:1')).rejects.toThrow();
    }
    await expect(pqOpen(utf8('basura'), keys.seed, 'hogar:1')).rejects.toThrow(/Formato/);
  });

  it('rechaza claves públicas de otro tamaño', async () => {
    await expect(pqSeal(utf8('x'), new Uint8Array(32), 'aad')).rejects.toThrow(/inválida/);
  });
});

describe('clave X-Wing firmada con Ed25519', () => {
  it('verifica solo con la firma de su dueña, su usuario y su versión', async () => {
    const identity = await generateIdentity();
    const intruder = await generateIdentity();
    const { publicKey } = await generatePqKeys();
    const signature = await signPqPublicKey(identity, 'user-1', 1, publicKey);
    const ok = { userId: 'user-1', keyVersion: 1, publicKey, signature, signPublicKey: identity.signPublicKey };
    expect(await verifyPqPublicKey(ok)).toBe(true);
    expect(await verifyPqPublicKey({ ...ok, signPublicKey: intruder.signPublicKey })).toBe(false);
    expect(await verifyPqPublicKey({ ...ok, userId: 'user-2' })).toBe(false);
    expect(await verifyPqPublicKey({ ...ok, keyVersion: 2 })).toBe(false);
    // El servidor no puede colar su propia clave X-Wing
    const swapped = (await generatePqKeys()).publicKey;
    expect(await verifyPqPublicKey({ ...ok, publicKey: swapped })).toBe(false);
  });
});

describe('semilla sellada', () => {
  it('se abre con la clave correcta y el contexto correcto, y debe generar la pública registrada', async () => {
    const s = await getSodium();
    const keys = await generatePqKeys();
    const kek = s.randombytes_buf(32);
    const sealed = await sealPqSeed(keys.seed, kek, 'passphrase');
    expect((await openPqSeed(sealed, kek, 'passphrase', keys.publicKey)).seed).toEqual(keys.seed);
    await expect(openPqSeed(sealed, kek, 'recovery', keys.publicKey)).rejects.toThrow();
    await expect(openPqSeed(sealed, s.randombytes_buf(32), 'passphrase', keys.publicKey)).rejects.toThrow();
    const other = await generatePqKeys();
    await expect(openPqSeed(sealed, kek, 'passphrase', other.publicKey)).rejects.toThrow(/no corresponde/);
  });
});
