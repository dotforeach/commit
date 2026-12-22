// Valida lo que arma la app en la migración poscuántica (CAPTURE_MIGRATION de test/migration_test.dart)
// contra los esquemas y las firmas REALES del backend.
import fs from 'node:fs';
import { updateKeysSchema, rewrapOwnSchema } from './be/src/users/keys.schemas.ts';
import { keyUpdateSignedMessage } from './be/src/users/key-update-signature.ts';
import { verifyEd25519, memberKeyPqSignedMessage, pqKeySignedMessage } from './be/src/auth/member-key-signature.ts';

const d = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const b = (x) => Buffer.from(x, 'base64');
let ok = true;
const check = (n, c, e = '') => { console.log(`${c ? '✓' : '✗'} ${n}${c ? '' : ' ' + e}`); if (!c) ok = false; };
const sign = b(d.signingPublicKey);
for (const [name, body] of [['publicar clave X-Wing', d.enrollment], ['sellar semilla con la frase', d.seal]]) {
  const r = updateKeysSchema.safeParse(body);
  check(`${name}: esquema`, r.success, r.success ? '' : JSON.stringify(r.error.issues));
  const f = {};
  for (const k of ['pqPublicKey', 'pqPublicKeySignature', 'pqEncryptedSeed', 'pqRecoveryEncryptedSeed']) if (body[k]) f[k] = b(body[k]);
  check(`${name}: firma`, verifyEd25519(sign, keyUpdateSignedMessage(d.userId, body.keyVersion, f), b(body.signature)));
}
check('clave X-Wing firmada por su Ed25519', verifyEd25519(sign, pqKeySignedMessage(d.userId, 1, b(d.enrollment.pqPublicKey)), b(d.enrollment.pqPublicKeySignature)));
for (const [name, items] of [['re-envolver (con X25519 + X-Wing)', d.rewraps], ['re-envolver (solo X-Wing)', d.rewrapsAfter]]) {
  const r = rewrapOwnSchema.safeParse({ items });
  check(`${name}: esquema`, r.success, r.success ? '' : JSON.stringify(r.error.issues));
  for (const it of items) check(`${name}: firma poscuántica`, verifyEd25519(sign, memberKeyPqSignedMessage(it.householdId, it.version, d.userId, b(it.wrappedKeyPq)), b(it.signaturePq)));
}
process.exit(ok ? 0 : 1);
