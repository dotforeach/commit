import 'dart:isolate';
import 'dart:typed_data';

import 'package:hashlib/hashlib.dart';
import 'package:unorm_dart/unorm_dart.dart' as unorm;

import 'aead.dart';
import 'b64.dart';

class KdfParams {
  const KdfParams({required this.alg, required this.opsLimit, required this.memLimit});
  factory KdfParams.fromJson(Map<String, dynamic> j) =>
      KdfParams(alg: j['alg'] as String, opsLimit: (j['opsLimit'] as num).toInt(), memLimit: (j['memLimit'] as num).toInt());
  final String alg;
  final int opsLimit;
  final int memLimit;
}

/// Argon2id (parallelism 1, v1.3) equivalente a `crypto_pwhash(32, …, ALG_ARGON2ID13)` de libsodium.
Uint8List _argon2id(String passphrase, Uint8List salt, int opsLimit, int memLimit) {
  final argon = Argon2(
    type: Argon2Type.argon2id,
    version: Argon2Version.v13,
    parallelism: 1,
    memorySizeKB: memLimit ~/ 1024,
    iterations: opsLimit,
    hashLength: 32,
    salt: salt,
  );
  return Uint8List.fromList(argon.convert(utf8Bytes(passphrase)).bytes);
}

/// Deriva la KEK (32 bytes) de la clave de descifrado. Corre en otro isolate para no congelar la UI.
Future<Uint8List> deriveKeyFromPassphrase(String passphrase, Uint8List salt, KdfParams params) {
  if (params.alg != 'argon2id13') throw CryptoException('KDF no soportado: ${params.alg}');
  final normalized = unorm.nfkc(passphrase);
  final ops = params.opsLimit;
  final mem = params.memLimit;
  return Isolate.run(() => _argon2id(normalized, salt, ops, mem));
}
