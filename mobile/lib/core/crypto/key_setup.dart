import 'dart:typed_data';

import 'package:cipherlib/cipherlib.dart';
import 'package:hashlib/hashlib.dart' show sha256;
import 'package:hashlib/random.dart' as rnd;

import 'aead.dart';
import 'b64.dart';
import 'default_categories.dart';
import 'identity.dart';
import 'kdf.dart';
import 'member_key.dart';
import 'pq.dart';
import 'recovery_phrase.dart';

/// Parámetros de Argon2id: los mismos que la web (3 pasadas, 128 MiB).
const defaultKdfParams = KdfParams(alg: 'argon2id13', opsLimit: 3, memLimit: 128 * 1024 * 1024);

Map<String, dynamic> kdfParamsJson(KdfParams p) => {'alg': p.alg, 'opsLimit': p.opsLimit, 'memLimit': p.memLimit};

Uint8List randomSalt() => Uint8List.fromList(rnd.randomBytes(16));

/// Claves nuevas: X25519 + Ed25519 (formato libsodium: semilla ‖ pública) + X-Wing.
Identity generateIdentity() {
  final boxSecret = Uint8List.fromList(rnd.randomBytes(32));
  final boxPublic = Uint8List.fromList(const X25519().keygen(seed: boxSecret).publicKey);
  final signSeed = Uint8List.fromList(rnd.randomBytes(32));
  final signPublic = Uint8List.fromList(const Ed25519().publicKey(signSeed));
  final pqSeed = Uint8List.fromList(rnd.randomBytes(pqSeedBytes));
  return Identity(
    boxPublicKey: boxPublic,
    boxSecretKey: boxSecret,
    signPublicKey: signPublic,
    signSecretKey: concatBytes([signSeed, signPublic]),
    pq: PqKeys(seed: pqSeed, publicKey: pqPublicKey(pqSeed)),
  );
}

/// Cifra las dos claves privadas (32 + 64 bytes) con una clave derivada.
Uint8List sealPrivateKeys(Identity i, Uint8List key, String context) =>
    aeadEncrypt(concatBytes([i.boxSecretKey, i.signSecretKey]), key, 'finanzas:user-keys:v1:$context');

Uint8List sealPqSeed(Uint8List seed, Uint8List key, String context) => aeadEncrypt(seed, key, pqSeedAad(context));

Uint8List signPqPublicKey(Identity i, String userId, int keyVersion, Uint8List publicKey) =>
    Uint8List.fromList(const Ed25519().sign(i.signSecretKey, pqKeySignedMessage(userId, keyVersion, publicKey)));

/// Campos de un cambio de claves (PUT /api/me/keys). Equivale a `key-update.ts`.
class KeyUpdate {
  KeyUpdate({this.encryptedPrivateKeys, this.kdfSalt, this.kdfParams, this.recoveryEncryptedKeys, this.recoveryKdfSalt, this.pqPublicKey, this.pqPublicKeySignature, this.pqEncryptedSeed, this.pqRecoveryEncryptedSeed});
  Uint8List? encryptedPrivateKeys, kdfSalt, recoveryEncryptedKeys, recoveryKdfSalt, pqPublicKey, pqPublicKeySignature, pqEncryptedSeed, pqRecoveryEncryptedSeed;
  KdfParams? kdfParams;
}

Uint8List _lp(Uint8List? b) {
  final bytes = b ?? Uint8List(0);
  final out = ByteData(4)..setUint32(0, bytes.length);
  return concatBytes([out.buffer.asUint8List(), bytes]);
}

/// Mensaje firmado: DEBE coincidir byte a byte con backend/src/users/key-update-signature.ts.
Uint8List keyUpdateSignedMessage(String userId, int keyVersion, KeyUpdate f) {
  final params = f.kdfParams == null ? null : utf8Bytes('${f.kdfParams!.alg}:${f.kdfParams!.opsLimit}:${f.kdfParams!.memLimit}');
  final pqFields = [f.pqPublicKey, f.pqPublicKeySignature, f.pqEncryptedSeed, f.pqRecoveryEncryptedSeed];
  final pq = pqFields.any((e) => e != null);
  final digest = sha256.convert(concatBytes([
    _lp(f.encryptedPrivateKeys),
    _lp(f.kdfSalt),
    _lp(params),
    _lp(f.recoveryEncryptedKeys),
    _lp(f.recoveryKdfSalt),
    if (pq) ...pqFields.map(_lp),
  ])).bytes;
  return concatBytes([utf8Bytes('finanzas:update-keys:${pq ? 'v2' : 'v1'}:$userId:$keyVersion:'), digest]);
}

/// Firma el pedido y lo arma como espera el servidor.
Map<String, dynamic> signedKeyUpdate(Identity i, String userId, int keyVersion, KeyUpdate f) {
  final sig = const Ed25519().sign(i.signSecretKey, keyUpdateSignedMessage(userId, keyVersion, f));
  String? b(Uint8List? v) => v == null ? null : toBase64(v);
  final body = <String, dynamic>{'keyVersion': keyVersion, 'signature': toBase64(sig)};
  if (f.encryptedPrivateKeys != null && f.kdfSalt != null && f.kdfParams != null) {
    body['passphrase'] = {'encryptedPrivateKeys': b(f.encryptedPrivateKeys), 'kdfSalt': b(f.kdfSalt), 'kdfParams': kdfParamsJson(f.kdfParams!)};
  }
  if (f.recoveryEncryptedKeys != null && f.recoveryKdfSalt != null) {
    body['recovery'] = {'recoveryEncryptedKeys': b(f.recoveryEncryptedKeys), 'recoveryKdfSalt': b(f.recoveryKdfSalt)};
  }
  for (final e in {'pqPublicKey': f.pqPublicKey, 'pqPublicKeySignature': f.pqPublicKeySignature, 'pqEncryptedSeed': f.pqEncryptedSeed, 'pqRecoveryEncryptedSeed': f.pqRecoveryEncryptedSeed}.entries) {
    if (e.value != null) body[e.key] = toBase64(e.value!);
  }
  return body;
}

/// Reemplaza la clave de descifrado: las claves privadas se vuelven a cifrar con la nueva. Si todavía no
/// hay clave X-Wing (cuenta anterior a la migración), se crea y se publica firmada.
Future<Map<String, dynamic>> buildPassphraseChange({
  required String userId,
  required int keyVersion,
  required Identity identity,
  required String newPassphrase,
  KdfParams params = defaultKdfParams,
}) async {
  final salt = randomSalt();
  final kek = await deriveKeyFromPassphrase(newPassphrase, salt, params);
  final f = KeyUpdate(encryptedPrivateKeys: sealPrivateKeys(identity, kek, 'passphrase'), kdfSalt: salt, kdfParams: params);
  if (identity.pq == null) {
    final seed = Uint8List.fromList(rnd.randomBytes(pqSeedBytes));
    identity.pq = PqKeys(seed: seed, publicKey: pqPublicKey(seed));
    f.pqPublicKey = identity.pq!.publicKey;
    f.pqPublicKeySignature = signPqPublicKey(identity, userId, keyVersion, identity.pq!.publicKey);
  }
  f.pqEncryptedSeed = sealPqSeed(identity.pq!.seed, kek, 'passphrase');
  return signedKeyUpdate(identity, userId, keyVersion, f);
}

/// Reemplaza la frase de recuperación (la anterior deja de abrir las claves).
Map<String, dynamic> buildRecoveryChange({required String userId, required int keyVersion, required Identity identity, required RecoveryPhrase codec, required List<String> phrase, bool hasPublishedPq = false}) {
  final salt = randomSalt();
  final rk = codec.recoveryKey(phrase, salt);
  final f = KeyUpdate(
    recoveryEncryptedKeys: sealPrivateKeys(identity, rk, 'recovery'),
    recoveryKdfSalt: salt,
    pqRecoveryEncryptedSeed: identity.pq != null && hasPublishedPq ? sealPqSeed(identity.pq!.seed, rk, 'recovery') : null,
  );
  return signedKeyUpdate(identity, userId, keyVersion, f);
}

class RegistrationForm {
  const RegistrationForm({required this.displayName, this.username, required this.email, required this.password, required this.passphrase, required this.recoveryPhrase, required this.baseCurrency, this.timezone = 'America/Panama'});
  final String displayName, email, password, passphrase, baseCurrency, timezone;
  final String? username;
  final List<String> recoveryPhrase;
}

class NewAccount {
  NewAccount(this.body, this.identity, this.householdId, this.householdKey);
  final Map<String, dynamic> body;
  final Identity identity;
  final String householdId;
  final Uint8List householdKey;
}

/// Registro de conocimiento cero: todas las claves se generan acá; al servidor solo llegan claves
/// públicas, claves privadas CIFRADAS y payloads cifrados. Equivale a `registration.service.ts`.
Future<NewAccount> buildRegistration(RegistrationForm form, RecoveryPhrase codec, String Function() newId) async {
  final userId = newId();
  final householdId = newId();
  final identity = generateIdentity();
  final pq = identity.pq!;
  final kdfSalt = randomSalt();
  final kek = await deriveKeyFromPassphrase(form.passphrase, kdfSalt, defaultKdfParams);
  final recoveryKdfSalt = randomSalt();
  final rk = codec.recoveryKey(form.recoveryPhrase, recoveryKdfSalt);

  final householdKey = Uint8List.fromList(rnd.randomBytes(32));
  final memberKey = wrapHouseholdKeyPq(householdKey: householdKey, householdId: householdId, version: 1, recipientUserId: userId, recipientPqPublicKey: pq.publicKey, signer: identity);

  final categories = [
    for (final c in defaultCategories)
      () {
        final id = newId();
        return {
          'id': id,
          'parentId': null,
          'kind': c.$2,
          'budgetGroup': c.$3,
          'systemKey': c.$1,
          'payload': toBase64(encryptPayload({'name': c.$6, 'icon': c.$4, 'color': c.$5}, householdKey, payloadAad('categories', id, householdId, 1))),
        };
      }(),
  ];

  final body = {
    'userId': userId,
    'email': form.email,
    'password': form.password,
    'displayName': form.displayName,
    if (form.username != null && form.username!.isNotEmpty) 'username': form.username,
    'locale': 'es-PA',
    'timezone': form.timezone,
    'keys': {
      'publicKey': toBase64(identity.boxPublicKey),
      'signingPublicKey': toBase64(identity.signPublicKey),
      'encryptedPrivateKeys': toBase64(sealPrivateKeys(identity, kek, 'passphrase')),
      'kdfSalt': toBase64(kdfSalt),
      'kdfParams': kdfParamsJson(defaultKdfParams),
      'recoveryEncryptedKeys': toBase64(sealPrivateKeys(identity, rk, 'recovery')),
      'recoveryKdfSalt': toBase64(recoveryKdfSalt),
      'pq': {
        'pqPublicKey': toBase64(pq.publicKey),
        'pqPublicKeySignature': toBase64(signPqPublicKey(identity, userId, 1, pq.publicKey)),
        'pqEncryptedSeed': toBase64(sealPqSeed(pq.seed, kek, 'passphrase')),
        'pqRecoveryEncryptedSeed': toBase64(sealPqSeed(pq.seed, rk, 'recovery')),
      },
    },
    'household': {
      'id': householdId,
      'baseCurrency': form.baseCurrency,
      'payload': toBase64(encryptPayload({'name': 'Finanzas de ${form.displayName}', 'financialLevel': 'LEVEL_0_START'}, householdKey, payloadAad('households', householdId, householdId, 1))),
      'memberKey': {'wrappedKeyPq': toBase64(memberKey.wrappedKeyPq), 'signaturePq': toBase64(memberKey.signaturePq)},
    },
    'categories': categories,
  };
  return NewAccount(body, identity, householdId, householdKey);
}
