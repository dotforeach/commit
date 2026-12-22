// Interoperabilidad con la web: los vectores de `fixtures/crypto_fixture.json` los generó el mismo
// código que usa el frontend (libsodium + @noble/post-quantum). Si estas pruebas pasan, la app
// móvil abre lo que cifra la web (y el backend).
import 'dart:convert';
import 'dart:io';

import 'package:commit_mobile/core/api/me.dart';
import 'package:commit_mobile/core/crypto/aead.dart';
import 'package:commit_mobile/core/crypto/b64.dart';
import 'package:commit_mobile/core/crypto/key_vault.dart';
import 'package:commit_mobile/core/crypto/sealed_box.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final fx = jsonDecode(File('test/fixtures/crypto_fixture.json').readAsStringSync()) as Map<String, dynamic>;

  Me buildMe({required bool pq}) {
    final keys = Map<String, dynamic>.from((fx['me'] as Map)['keys'] as Map);
    final wrap = fx['wrap'] as Map<String, dynamic>;
    if (!pq) {
      keys['pqPublicKey'] = null;
      keys['pqPublicKeySignature'] = null;
      keys['pqEncryptedSeed'] = null;
    }
    return Me.fromJson({
      'user': {'id': fx['userId'], 'email': 'a@b.c', 'displayName': 'Ana', 'username': null, 'defaultHouseholdId': fx['householdId']},
      'keys': keys,
      'households': [
        {
          'id': fx['householdId'],
          'baseCurrency': 'USD',
          'isPersonal': true,
          'currentKeyVersion': 1,
          'payload': '',
          'keyVersion': 1,
          'role': 'OWNER',
          'status': 'ACTIVE',
          'memberKeys': [
            {
              'version': 1,
              'wrappedKey': pq ? null : wrap['wrappedKey'],
              'signature': pq ? null : wrap['signature'],
              'wrappedKeyPq': pq ? wrap['wrappedKeyPq'] : null,
              'signaturePq': pq ? wrap['signaturePq'] : null,
              'wrappedById': fx['userId'],
              'wrappedBySigningPublicKey': null,
            }
          ],
        }
      ],
    });
  }

  test('desbloquea con X-Wing (poscuántico) y descifra un payload de la web', () async {
    final vault = KeyVault();
    await vault.unlockWithPassphrase(buildMe(pq: true), fx['passphrase'] as String);
    final key = vault.householdKey(fx['householdId'] as String, 1);
    expect(toBase64(key), fx['householdKey']);
    final json = decryptPayload(
      fromBase64(fx['payloadB64'] as String),
      key,
      payloadAad('accounts', fx['accId'] as String, fx['householdId'] as String, 1),
    ) as Map<String, dynamic>;
    expect(json, fx['payload']);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('desbloquea con el sobre clásico (crypto_box_seal) de cuentas sin migrar', () async {
    final vault = KeyVault();
    await vault.unlockWithPassphrase(buildMe(pq: false), fx['passphrase'] as String);
    expect(toBase64(vault.householdKey(fx['householdId'] as String, 1)), fx['householdKey']);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('una clave de descifrado incorrecta se rechaza', () async {
    final vault = KeyVault();
    await expectLater(vault.unlockWithPassphrase(buildMe(pq: true), 'otra clave'), throwsA(isA<WrongPassphraseException>()));
    expect(vault.isUnlocked, isFalse);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('crypto_box_open_easy abre un mensaje de la web', () {
    final m = fx['boxMsg'] as Map<String, dynamic>;
    final plain = boxOpen(fromBase64(m['blob'] as String), fromBase64(m['mePublicKey'] as String), fromBase64(m['peerSecretKey'] as String));
    expect(utf8.decode(plain), m['text']);
  });

  test('un payload movido a otra fila no descifra (AAD)', () {
    final key = fromBase64(fx['householdKey'] as String);
    expect(
      () => decryptPayload(fromBase64(fx['payloadB64'] as String), key, payloadAad('accounts', 'otro-id', fx['householdId'] as String, 1)),
      throwsA(isA<CryptoException>()),
    );
  });

  test('cifrar y descifrar ida y vuelta', () {
    final key = fromBase64(fx['householdKey'] as String);
    final blob = encryptPayload({'amount': '12.5', 'description': 'Café ☕'}, key, 'transactions:x:y:1');
    expect(decryptPayload(blob, key, 'transactions:x:y:1'), {'amount': '12.5', 'description': 'Café ☕'});
  });
}
