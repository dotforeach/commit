// Verifica con libsodium y @noble/post-quantum (lo que usa la web) los envoltorios que armó la app:
//   CAPTURE_WRAP=/tmp/wraps.json flutter test test/wrap_interop_test.dart
//   node tool/verify_wraps.mjs /tmp/wraps.json     (con libsodium-wrappers-sumo y @noble/post-quantum instalados)
import sodium from 'libsodium-wrappers-sumo';
import { ml_kem768_x25519 as xwing } from '@noble/post-quantum/hybrid.js';
import fs from 'node:fs';

await sodium.ready;
const d = JSON.parse(fs.readFileSync(process.argv[2], 'utf8'));
const b = (x) => sodium.from_base64(x, sodium.base64_variants.ORIGINAL);
const enc = (s) => new TextEncoder().encode(s);
const cat = (...a) => Uint8Array.from(a.flatMap((x) => [...x]));
const signer = b(d.signerSignPublicKey);
const expected = b(d.householdKey);
const w = d.wraps;
let ok = true;
const check = (name, cond) => { console.log(cond ? '✓' : '✗', name); ok &&= cond; };

// Clásico: sobre sellado + firma v1
const wrapped = b(w.wrappedKey);
check('firma clásica', sodium.crypto_sign_verify_detached(b(w.signature), cat(enc(`finanzas:member-key:v1:${d.householdId}:${d.version}:${d.userId}:`), wrapped), signer));
const opened = sodium.crypto_box_seal_open(wrapped, b(d.boxPublicKey), b(d.boxSecretKey));
check('sobre clásico abre con libsodium', sodium.memcmp(opened, expected));

// Poscuántico: 0x02 ‖ ct X-Wing ‖ AEAD(secreto compartido), firma v2
const pq = b(w.wrappedKeyPq);
check('firma poscuántica', sodium.crypto_sign_verify_detached(b(w.signaturePq), cat(enc(`finanzas:member-key:v2:${d.householdId}:${d.version}:${d.userId}:`), pq), signer));
const shared = xwing.decapsulate(pq.slice(1, 1 + 1120), b(d.pqSeed));
const blob = pq.slice(1 + 1120);
const key = new Uint8Array(shared);
const plain = sodium.crypto_aead_xchacha20poly1305_ietf_decrypt(null, blob.slice(25), enc(`finanzas:member-key:v2:${d.householdId}:${d.version}:${d.userId}`), blob.slice(1, 25), key);
check('sobre X-Wing abre con @noble + libsodium', sodium.memcmp(plain, expected));

// Tamaños que exige el backend (member-key-wraps.ts)
check('tamaños: 80 clásico, 1194 poscuántico, firmas de 64', wrapped.length === 80 && pq.length === 1 + 1120 + 1 + 24 + 32 + 16 && b(w.signature).length === 64 && b(w.signaturePq).length === 64);

// Huella
const fp = sodium.to_hex(sodium.crypto_generichash(16, cat(b(d.myBoxPublicKey), signer), null)).match(/.{4}/g).join(' ').toUpperCase();
check('huella igual a la de la web', fp === d.myFingerprint);
// Conversación privada (direct-key.ts + messages.service.ts)
const dk = d.direct;
const dkAad = (u, p) => enc(`finanzas:direct-key:v1:${d.householdId}:${u}:${p}`);
const copy = dk.body.peer;
const dkWrapped = b(copy.wrappedKeyPq);
check('firma de la clave de conversación', sodium.crypto_sign_verify_detached(b(copy.signaturePq), cat(enc(`finanzas:direct-key:v1:${d.householdId}:${d.userId}:${d.myUserId}:`), dkWrapped), signer));
const dkShared = new Uint8Array(xwing.decapsulate(dkWrapped.slice(1, 1 + 1120), b(d.pqSeed)));
const dkBlob = dkWrapped.slice(1 + 1120);
const dkKey = sodium.crypto_aead_xchacha20poly1305_ietf_decrypt(null, dkBlob.slice(25), dkAad(d.userId, d.myUserId), dkBlob.slice(1, 25), dkShared);
check('clave de conversación abre con @noble + libsodium', sodium.memcmp(dkKey, b(dk.key)));
const mBlob = b(dk.message);
const mPlain = JSON.parse(new TextDecoder().decode(sodium.crypto_aead_xchacha20poly1305_ietf_decrypt(null, mBlob.slice(25), enc(`messages:direct:${dk.msgId}:${d.householdId}`), mBlob.slice(1, 25), dkKey)));
check('mensaje privado se abre y trae su sobre', mPlain.v === 1 && mPlain.id === dk.msgId && mPlain.from === d.myUserId && mPlain.to === d.userId && mPlain.text === 'hola ñandú');
const cb = b(dk.classic);
const cPlain = new TextDecoder().decode(sodium.crypto_box_open_easy(cb.slice(24), cb.slice(0, 24), b(d.myBoxPublicKey), b(d.boxSecretKey)));
check('mensaje clásico (crypto_box_easy) abre con libsodium', cPlain === 'clásico');
process.exit(ok ? 0 : 1);
