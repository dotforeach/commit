import type { APIRequestContext } from '@playwright/test';
import { entropyToMnemonic } from '@scure/bip39';
import { wordlist } from '@scure/bip39/wordlists/spanish.js';
import sodium from 'libsodium-wrappers-sumo';

/**
 * Crea por la API una cuenta con el formato ANTERIOR al cifrado poscuántico (solo X25519), como
 * las que ya existen en producción. Replica byte a byte lo que hacía el navegador:
 * - claves privadas: XChaCha20-Poly1305, formato v1 ‖ nonce ‖ ct, AAD "finanzas:user-keys:v1:<contexto>";
 * - KEK = Argon2id(clave NFKC); RK = BLAKE2b(entropía de la frase, clave = sal);
 * - hogar: sealed box X25519 + firma Ed25519 "finanzas:member-key:v1:…".
 */
export async function createLegacyAccount(request: APIRequestContext, a: { name: string; email: string; password: string; passphrase: string }) {
  await sodium.ready;
  const s = sodium;
  const userId = crypto.randomUUID();
  const householdId = crypto.randomUUID();
  const box = s.crypto_box_keypair();
  const sign = s.crypto_sign_keypair();
  // Mínimos que acepta el servidor (64 MiB, 2 pasadas): rápido para el test.
  const kdfParams = { alg: 'argon2id13' as const, opsLimit: 2, memLimit: 64 * 1024 * 1024 };

  const aead = (plain: Uint8Array | string, key: Uint8Array, aad: string) => {
    const nonce = s.randombytes_buf(24);
    const ct = s.crypto_aead_xchacha20poly1305_ietf_encrypt(plain, aad, null, nonce, key);
    const out = new Uint8Array(1 + 24 + ct.length);
    out[0] = 1;
    out.set(nonce, 1);
    out.set(ct, 25);
    return out;
  };
  const b64 = (u: Uint8Array) => s.to_base64(u, s.base64_variants.ORIGINAL);

  const privates = new Uint8Array(96);
  privates.set(box.privateKey, 0);
  privates.set(sign.privateKey, 32);

  const kdfSalt = s.randombytes_buf(16);
  const kek = s.crypto_pwhash(32, a.passphrase.normalize('NFKC'), kdfSalt, kdfParams.opsLimit, kdfParams.memLimit, s.crypto_pwhash_ALG_ARGON2ID13);

  const entropy = s.randombytes_buf(32);
  const phrase = entropyToMnemonic(entropy, wordlist).split(' ');
  const recoveryKdfSalt = s.randombytes_buf(16);
  const rk = s.crypto_generichash(32, entropy, recoveryKdfSalt);

  const householdKey = s.crypto_aead_xchacha20poly1305_ietf_keygen();
  const wrappedKey = s.crypto_box_seal(householdKey, box.publicKey);
  const prefix = new TextEncoder().encode(`finanzas:member-key:v1:${householdId}:1:${userId}:`);
  const signed = new Uint8Array(prefix.length + wrappedKey.length);
  signed.set(prefix);
  signed.set(wrappedKey, prefix.length);

  const body = {
    userId,
    email: a.email,
    password: a.password,
    displayName: a.name,
    locale: 'es-PA',
    timezone: 'America/Panama',
    keys: {
      publicKey: b64(box.publicKey),
      signingPublicKey: b64(sign.publicKey),
      encryptedPrivateKeys: b64(aead(privates, kek, 'finanzas:user-keys:v1:passphrase')),
      kdfSalt: b64(kdfSalt),
      kdfParams,
      recoveryEncryptedKeys: b64(aead(privates, rk, 'finanzas:user-keys:v1:recovery')),
      recoveryKdfSalt: b64(recoveryKdfSalt),
    },
    household: {
      id: householdId,
      baseCurrency: 'USD',
      payload: b64(aead(JSON.stringify({ name: `Finanzas de ${a.name}`, financialLevel: 'LEVEL_0_START' }), householdKey, `households:${householdId}:${householdId}:1`)),
      memberKey: { wrappedKey: b64(wrappedKey), signature: b64(s.crypto_sign_detached(signed, sign.privateKey)) },
    },
    categories: [],
  };
  const res = await request.post('/api/auth/register', { data: body });
  if (!res.ok()) throw new Error(`registro viejo: ${res.status()} ${await res.text()}`);
  return { userId, phrase };
}
