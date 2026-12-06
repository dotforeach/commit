import { ml_kem768_x25519 } from '@noble/post-quantum/hybrid.js';
import sodium from 'libsodium-wrappers';

export const PQ_CIPHERTEXT_BYTES = 1120;

/**
 * Sella un dato con X-Wing (X25519 + ML-KEM-768) para quien tenga la clave pública. MISMO formato
 * que frontend/src/app/core/crypto/pq.ts: 0x02 ‖ ct X-Wing(1120) ‖ 0x01 ‖ nonce(24) ‖ XChaCha20-Poly1305.
 * El secreto compartido es la clave AEAD; el AAD ata el sobre a su uso.
 */
export async function pqSeal(plaintext: Uint8Array, recipientPublicKey: Uint8Array, aad: string): Promise<Buffer> {
  await sodium.ready;
  const { cipherText, sharedSecret } = ml_kem768_x25519.encapsulate(recipientPublicKey);
  try {
    const nonce = sodium.randombytes_buf(sodium.crypto_aead_xchacha20poly1305_ietf_NPUBBYTES);
    const sealed = sodium.crypto_aead_xchacha20poly1305_ietf_encrypt(plaintext, aad, null, nonce, sharedSecret);
    return Buffer.concat([Buffer.from([0x02]), cipherText, Buffer.from([0x01]), nonce, sealed]);
  } finally {
    sodium.memzero(sharedSecret);
  }
}

/** Solo para pruebas: abre un sobre con la semilla X-Wing. */
export async function pqOpenForTests(blob: Uint8Array, seed: Uint8Array, aad: string): Promise<Uint8Array> {
  await sodium.ready;
  if (blob[0] !== 0x02 || blob[1 + PQ_CIPHERTEXT_BYTES] !== 0x01) throw new Error('Formato poscuántico desconocido');
  const ss = ml_kem768_x25519.decapsulate(blob.subarray(1, 1 + PQ_CIPHERTEXT_BYTES), seed);
  const rest = blob.subarray(2 + PQ_CIPHERTEXT_BYTES);
  return sodium.crypto_aead_xchacha20poly1305_ietf_decrypt(null, rest.subarray(24), aad, rest.subarray(0, 24), ss);
}
