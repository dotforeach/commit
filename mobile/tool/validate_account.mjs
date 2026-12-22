// Valida lo que arma la app al crear cuenta y al cambiar claves (volcado por test/account_test.dart con
// CAPTURE_ACCOUNT) contra los esquemas REALES del backend, y lo abre con libsodium + @scure/bip39 (como la web).
// Uso (desde una carpeta con zod, tsx, libsodium-wrappers-sumo, @scure/bip39 y copias de backend/src en ./be/src):
//   npx tsx validate_account.mjs /tmp/account.json
import fs from 'node:fs';
import { mnemonicToEntropy } from '@scure/bip39';
import { wordlist } from '@scure/bip39/wordlists/spanish.js';
import _s from 'libsodium-wrappers-sumo';
import { registerSchema } from './be/src/auth/auth.schemas.ts';
import { updateKeysSchema } from './be/src/users/keys.schemas.ts';
import { keyUpdateSignedMessage } from './be/src/users/key-update-signature.ts';
import { pqKeySignedMessage, verifyEd25519 } from './be/src/auth/member-key-signature.ts';

await _s.ready;
const s = _s;
const d = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const b = (x) => Buffer.from(x, 'base64');
let ok = true;
const check = (name, cond, extra = '') => { console.log(`${cond ? '✓' : '✗'} ${name}${cond ? '' : ' ' + extra}`); if (!cond) ok = false; };
const enc = (t) => new TextEncoder().encode(t);

const reg = registerSchema.safeParse(d.register);
check('registro: cumple el esquema del backend', reg.success, reg.success ? '' : JSON.stringify(reg.error.issues));

const k = d.register.keys;
const open = (blob, key, aad) => { const u = new Uint8Array(blob); return s.crypto_aead_xchacha20poly1305_ietf_decrypt(null, u.slice(25), enc(aad), u.slice(1, 25), key); };
const kek = s.crypto_pwhash(32, d.passphrase.normalize('NFKC'), b(k.kdfSalt), k.kdfParams.opsLimit, k.kdfParams.memLimit, s.crypto_pwhash_ALG_ARGON2ID13);
const plain = open(b(k.encryptedPrivateKeys), kek, 'finanzas:user-keys:v1:passphrase');
check('la clave de descifrado abre las claves privadas (libsodium)', plain.length === 96 && Buffer.from(s.crypto_scalarmult_base(plain.slice(0, 32))).equals(b(k.publicKey)) && Buffer.from(s.crypto_sign_ed25519_sk_to_pk(plain.slice(32))).equals(b(k.signingPublicKey)));
const rk = s.crypto_generichash(32, mnemonicToEntropy(d.phrase.join(' '), wordlist), b(k.recoveryKdfSalt));
const plain2 = open(b(k.recoveryEncryptedKeys), rk, 'finanzas:user-keys:v1:recovery');
check('la frase (@scure/bip39) abre las claves privadas', Buffer.from(plain2).equals(Buffer.from(plain)));
const seed = open(b(k.pq.pqEncryptedSeed), kek, 'finanzas:pq-seed:v1:passphrase');
const seed2 = open(b(k.pq.pqRecoveryEncryptedSeed), rk, 'finanzas:pq-seed:v1:recovery');
check('semilla X-Wing abre con clave y con frase', Buffer.from(seed).equals(Buffer.from(seed2)) && seed.length === 32);
check('clave X-Wing firmada por su Ed25519', verifyEd25519(b(k.signingPublicKey), pqKeySignedMessage(d.userId, 1, b(k.pq.pqPublicKey)), b(k.pq.pqPublicKeySignature)));

// Cambios de claves: esquema + firma tal como la verifica el backend
for (const [name, body] of [['cambio de clave de descifrado', d.passphraseChange], ['cambio de frase', d.recoveryChange]]) {
  const r = updateKeysSchema.safeParse(body);
  check(`${name}: cumple el esquema`, r.success, r.success ? '' : JSON.stringify(r.error.issues));
  const f = {
    encryptedPrivateKeys: body.passphrase && b(body.passphrase.encryptedPrivateKeys), kdfSalt: body.passphrase && b(body.passphrase.kdfSalt), kdfParams: body.passphrase?.kdfParams,
    recoveryEncryptedKeys: body.recovery && b(body.recovery.recoveryEncryptedKeys), recoveryKdfSalt: body.recovery && b(body.recovery.recoveryKdfSalt),
    pqPublicKey: body.pqPublicKey && b(body.pqPublicKey), pqPublicKeySignature: body.pqPublicKeySignature && b(body.pqPublicKeySignature),
    pqEncryptedSeed: body.pqEncryptedSeed && b(body.pqEncryptedSeed), pqRecoveryEncryptedSeed: body.pqRecoveryEncryptedSeed && b(body.pqRecoveryEncryptedSeed),
  };
  for (const key of Object.keys(f)) if (f[key] === undefined) delete f[key];
  check(`${name}: la firma Ed25519 la acepta el backend`, verifyEd25519(b(k.signingPublicKey), keyUpdateSignedMessage(d.userId, body.keyVersion, f), b(body.signature)));
}
// La clave de descifrado nueva abre las claves; la frase nueva abre las suyas
const pc = d.passphraseChange.passphrase;
const kek2 = s.crypto_pwhash(32, d.newPassphrase.normalize('NFKC'), b(pc.kdfSalt), pc.kdfParams.opsLimit, pc.kdfParams.memLimit, s.crypto_pwhash_ALG_ARGON2ID13);
check('la clave de descifrado NUEVA abre las claves', Buffer.from(open(b(pc.encryptedPrivateKeys), kek2, 'finanzas:user-keys:v1:passphrase')).equals(Buffer.from(plain)));
const rc = d.recoveryChange.recovery;
const rk2 = s.crypto_generichash(32, mnemonicToEntropy(d.newPhrase.join(' '), wordlist), b(rc.recoveryKdfSalt));
check('la frase NUEVA abre las claves y la semilla', Buffer.from(open(b(rc.recoveryEncryptedKeys), rk2, 'finanzas:user-keys:v1:recovery')).equals(Buffer.from(plain)) && Buffer.from(open(b(d.recoveryChange.pqRecoveryEncryptedSeed), rk2, 'finanzas:pq-seed:v1:recovery')).equals(Buffer.from(seed)));
process.exit(ok ? 0 : 1);
