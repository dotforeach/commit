import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:commit_mobile/core/api/me.dart';
import 'package:commit_mobile/core/crypto/b64.dart';
import 'package:commit_mobile/core/crypto/kdf.dart';
import 'package:commit_mobile/core/crypto/key_setup.dart';
import 'package:commit_mobile/core/crypto/key_vault.dart';
import 'package:commit_mobile/core/crypto/identity.dart';
import 'package:commit_mobile/core/crypto/member_key.dart';
import 'package:commit_mobile/core/crypto/pq.dart';
import 'package:commit_mobile/core/crypto/sealed_box.dart';
import 'package:commit_mobile/data/receipts.dart';
import 'package:commit_mobile/core/crypto/recovery_phrase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hashlib/random.dart' as rnd;

void main() {
  test('migración poscuántica de una cuenta antigua: publicar X-Wing, re-envolver, sellar con la frase', () async {
    final codec = RecoveryPhrase(File('assets/bip39_es.txt').readAsLinesSync().where((l) => l.isNotEmpty).toList());
    const userId = '0198a1b2-0000-7000-8000-000000000001', hid = '0198a1b2-0000-7000-8000-000000000002';
    const params = KdfParams(alg: 'argon2id13', opsLimit: 2, memLimit: 64 * 1024 * 1024);
    final id = generateIdentity()..pq = null; // cuenta antigua: solo X25519 + Ed25519
    final salt = randomSalt();
    final kek = await deriveKeyFromPassphrase('clave de descifrado larga', salt, params);
    final phrase = codec.generate();
    final rSalt = randomSalt();
    final rk = codec.recoveryKey(phrase, rSalt);
    final hk = Uint8List.fromList(rnd.randomBytes(32));
    final w = wrapHouseholdKey(householdKey: hk, householdId: hid, version: 1, recipientUserId: userId, recipientPublicKey: id.boxPublicKey, signer: id);
    Me me({Map<String, dynamic> extra = const {}, List<Map<String, dynamic>> mk = const []}) => Me.fromJson({
          'user': {'id': userId, 'email': 'a@b.c', 'displayName': 'A', 'username': null, 'defaultHouseholdId': hid},
          'keys': {
            'keyVersion': 1,
            'publicKey': toBase64(id.boxPublicKey),
            'signingPublicKey': toBase64(id.signPublicKey),
            'encryptedPrivateKeys': toBase64(sealPrivateKeys(id, kek, 'passphrase')),
            'kdfSalt': toBase64(salt),
            'kdfParams': kdfParamsJson(params),
            'recoveryEncryptedKeys': toBase64(sealPrivateKeys(id, rk, 'recovery')),
            'recoveryKdfSalt': toBase64(rSalt),
            ...extra,
          },
          'households': [
            {
              'id': hid, 'baseCurrency': 'USD', 'isPersonal': true, 'currentKeyVersion': 1, 'payload': '', 'keyVersion': 1, 'role': 'OWNER', 'status': 'ACTIVE',
              'memberKeys': mk.isNotEmpty ? mk : [{'version': 1, 'wrappedKey': toBase64(w.wrappedKey), 'signature': toBase64(w.signature), 'wrappedById': userId, 'wrappedBySigningPublicKey': toBase64(id.signPublicKey)}],
            },
          ],
        });

    final vault = KeyVault();
    vault.unlockWithKek(me(), kek);
    final enrollment = vault.takePendingEnrollment();
    expect(enrollment, isNotNull);
    expect(enrollment!['pqPublicKey'], isNotNull);
    expect(vault.takePendingEnrollment(), isNull);
    expect(vault.canUseDirectKeys, isFalse); // todavía no publicada

    // El servidor ya publicó la clave: reabro con mi Me nuevo
    final pq = vault.identity.pq!;
    final published = me(extra: {'pqPublicKey': enrollment['pqPublicKey'], 'pqPublicKeySignature': enrollment['pqPublicKeySignature'], 'pqEncryptedSeed': enrollment['pqEncryptedSeed']});
    vault.reloadHouseholdKeys(published);
    expect(vault.canUseDirectKeys, isTrue);
    final rewraps = vault.ownRewraps(published);
    expect(rewraps.length, 1);
    expect(rewraps.first['wrappedKeyPq'], isNotNull);
    expect(rewraps.first['wrappedKey'], isNotNull); // aún con X25519: la frase no selló la semilla

    final seal = vault.buildPqRecoverySeal(published, codec, phrase);
    expect(seal['pqRecoveryEncryptedSeed'], isNotNull);
    expect(() => vault.buildPqRecoverySeal(published, codec, codec.generate()), throwsA(isA<WrongRecoveryPhraseException>()));

    // Tras sellar: solo poscuántico
    final complete = me(extra: {'pqPublicKey': enrollment['pqPublicKey'], 'pqPublicKeySignature': enrollment['pqPublicKeySignature'], 'pqEncryptedSeed': enrollment['pqEncryptedSeed'], 'pqRecoveryEncryptedSeed': seal['pqRecoveryEncryptedSeed']});
    final after = vault.ownRewraps(complete);
    expect(after.single.containsKey('wrappedKey'), isFalse);
    expect(pq.seed.length, 32);

    final out = Platform.environment['CAPTURE_MIGRATION'];
    if (out != null) {
      File(out).writeAsStringSync(jsonEncode({'userId': userId, 'signingPublicKey': toBase64(id.signPublicKey), 'enrollment': enrollment, 'rewraps': rewraps, 'seal': seal, 'rewrapsAfter': after, 'householdId': hid}));
    }
  }, timeout: const Timeout(Duration(minutes: 2)));

  test('bandeja de comprobantes: se abre lo sellado con X-Wing y con crypto_box_seal', () {
    final id = generateIdentity();
    final vault = KeyVault()..unlockWithIdentity(_meFor(id), id);
    final json = utf8.encode(jsonEncode({'source': 'upload', 'extraction': {'merchant': 'Súper 99', 'total': '12.50', 'currency': 'USD', 'date': '2026-12-20', 'category': 'groceries', 'documentType': 'purchase', 'items': [{'description': 'Leche', 'amount': '2.50'}], 'confidence': 0.9}}));
    final aad = ReceiptsRepository.aad('u1');
    final pqSealed = pqSeal(Uint8List.fromList(json), id.pq!.publicKey, aad);
    final classic = boxSeal(Uint8List.fromList(json), id.boxPublicKey);
    for (final sealed in [pqSealed, classic]) {
      final r = Receipt.fromJson('r1', '2026-12-20T10:00:00Z', jsonDecode(utf8.decode(vault.openSealed(sealed, pqAad: aad))) as Map<String, dynamic>);
      expect(r.merchant, 'Súper 99');
      expect(r.total, '12.50');
      expect(r.items.single.description, 'Leche');
    }
  });
}

Me _meFor(Identity id) => Me.fromJson({
      'user': {'id': 'u1', 'email': 'a@b.c', 'displayName': 'A', 'username': null, 'defaultHouseholdId': null},
      'keys': {'keyVersion': 1, 'publicKey': toBase64(id.boxPublicKey), 'signingPublicKey': toBase64(id.signPublicKey), 'encryptedPrivateKeys': '', 'kdfSalt': '', 'kdfParams': {'alg': 'argon2id13', 'opsLimit': 2, 'memLimit': 67108864}},
      'households': <Map<String, dynamic>>[],
    });
