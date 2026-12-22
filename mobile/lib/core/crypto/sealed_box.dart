import 'dart:typed_data';

import 'package:cipherlib/cipherlib.dart';
import 'package:hashlib/hashlib.dart';

import 'aead.dart';
import 'b64.dart';

int _rotl(int v, int n) => ((v << n) | (v >>> (32 - n))) & 0xffffffff;

/// HSalsa20 (NaCl): deriva la clave de `crypto_box` a partir del secreto compartido X25519.
Uint8List hsalsa20(Uint8List key, Uint8List nonce16) {
  int le(Uint8List b, int o) => b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24);
  final x = List<int>.filled(16, 0);
  x[0] = 0x61707865;
  x[5] = 0x3320646e;
  x[10] = 0x79622d32;
  x[15] = 0x6b206574;
  for (var i = 0; i < 4; i++) {
    x[1 + i] = le(key, 4 * i);
    x[11 + i] = le(key, 16 + 4 * i);
    x[6 + i] = le(nonce16, 4 * i);
  }
  void qr(int a, int b, int c, int d) {
    x[b] ^= _rotl((x[a] + x[d]) & 0xffffffff, 7);
    x[c] ^= _rotl((x[b] + x[a]) & 0xffffffff, 9);
    x[d] ^= _rotl((x[c] + x[b]) & 0xffffffff, 13);
    x[a] ^= _rotl((x[d] + x[c]) & 0xffffffff, 18);
  }

  for (var i = 0; i < 10; i++) {
    qr(0, 4, 8, 12);
    qr(5, 9, 13, 1);
    qr(10, 14, 2, 6);
    qr(15, 3, 7, 11);
    qr(0, 1, 2, 3);
    qr(5, 6, 7, 4);
    qr(10, 11, 8, 9);
    qr(15, 12, 13, 14);
  }
  final out = Uint8List(32);
  final bd = ByteData.sublistView(out);
  const idx = [0, 5, 10, 15, 6, 7, 8, 9];
  for (var i = 0; i < 8; i++) {
    bd.setUint32(4 * i, x[idx[i]], Endian.little);
  }
  return out;
}

/// `crypto_box_beforenm`: clave simétrica entre dos pares X25519.
Uint8List _boxKey(List<int> peerPublic, List<int> mySecret) {
  final shared = const X25519().sharedSecret(mySecret, peerPublic).bytes;
  return hsalsa20(Uint8List.fromList(shared), Uint8List(16));
}

/// `crypto_box_seal_open` de libsodium: epk(32) ‖ mac(16) ‖ cifrado, con nonce = BLAKE2b-24(epk ‖ pk).
Uint8List boxSealOpen(Uint8List sealed, Uint8List publicKey, Uint8List secretKey) {
  if (sealed.length < 32 + 16) throw const CryptoException('Sobre inválido');
  final epk = sealed.sublist(0, 32);
  final nonce = Blake2b(24).convert(concatBytes([epk, publicKey])).bytes;
  final box = XSalsa20Poly1305(_boxKey(epk, secretKey));
  try {
    return box.open(concatBytes([nonce, sealed.sublist(32)]));
  } on AuthenticationException {
    throw const CryptoException('No se pudo abrir el sobre');
  } finally {
    box.dispose();
  }
}

/// `crypto_box_open_easy`: nonce(24) ‖ mac(16) ‖ cifrado, entre mi clave privada y la pública del otro.
Uint8List boxOpen(Uint8List blob, Uint8List peerPublicKey, Uint8List mySecretKey) {
  final box = XSalsa20Poly1305(_boxKey(peerPublicKey, mySecretKey));
  try {
    return box.open(blob);
  } on AuthenticationException {
    throw const CryptoException('No se pudo abrir el mensaje');
  } finally {
    box.dispose();
  }
}

/// `crypto_box_seal` de libsodium: epk(32) ‖ mac(16) ‖ cifrado, con nonce = BLAKE2b-24(epk ‖ pk).
Uint8List boxSeal(Uint8List message, Uint8List recipientPublicKey) {
  final eph = const X25519().keygen();
  final epk = Uint8List.fromList(eph.publicKey);
  final nonce = Uint8List.fromList(Blake2b(24).convert(concatBytes([epk, recipientPublicKey])).bytes);
  final box = XSalsa20Poly1305(_boxKey(recipientPublicKey, eph.privateKey));
  try {
    final macAndCipher = box.encrypt(message, nonce: nonce);
    return concatBytes([epk, macAndCipher]);
  } finally {
    box.dispose();
  }
}

/// `crypto_box_easy`: nonce(24) ‖ mac(16) ‖ cifrado, entre mi clave privada y la pública del otro.
Uint8List boxEasy(Uint8List message, Uint8List peerPublicKey, Uint8List mySecretKey) {
  final box = XSalsa20Poly1305(_boxKey(peerPublicKey, mySecretKey));
  try {
    return Uint8List.fromList(box.seal(message));
  } finally {
    box.dispose();
  }
}
