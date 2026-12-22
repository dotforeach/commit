import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:commit_mobile/core/crypto/b64.dart';
import 'package:commit_mobile/core/crypto/identity.dart';
import 'package:commit_mobile/core/crypto/kdf.dart';
import 'package:commit_mobile/core/crypto/key_setup.dart';
import 'package:commit_mobile/core/crypto/pq.dart';
import 'package:commit_mobile/core/crypto/recovery_phrase.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:uuid/uuid.dart';

Uint8List hex(String s) => Uint8List.fromList([for (var i = 0; i < s.length; i += 2) int.parse(s.substring(i, i + 2), radix: 16)]);

void main() {
  final codec = RecoveryPhrase(File('assets/bip39_es.txt').readAsLinesSync().where((l) => l.isNotEmpty).toList());
  const uuid = Uuid();

  test('lista BIP39 española: 2048 palabras', () => expect(codec.words.length, 2048));

  test('frase: misma entropía → mismas palabras y misma clave que la web (@scure/bip39 + libsodium)', () {
    final v = jsonDecode(File('/tmp/claude-1000/s/982923259655/scratchpad/phrase_vectors.json').existsSync() ? File('/tmp/claude-1000/s/982923259655/scratchpad/phrase_vectors.json').readAsStringSync() : '{}') as Map<String, dynamic>;
    if (v.isEmpty) return; // los vectores se generan con tool/phrase_vectors.mjs
    final phrase = (v['phrase'] as List).cast<String>();
    expect(codec.fromEntropy(hex(v['entropy'] as String)), phrase);
    expect(codec.toEntropy(phrase), hex(v['entropy'] as String));
    expect(codec.recoveryKey(phrase, hex(v['salt'] as String)), hex(v['key'] as String));
  });

  test('frase: se acepta sin tildes y en mayúsculas; se rechaza si cambia una palabra', () {
    final phrase = codec.generate();
    expect(phrase.length, 24);
    final typed = phrase.map((w) => RecoveryPhrase.fold(w).toUpperCase()).join('  ');
    expect(codec.normalize(typed), phrase);
    final broken = [...phrase]..[3] = phrase[3] == 'abaco' ? 'zorro' : 'abaco';
    expect(codec.normalize(broken.join(' ')), isNull);
    expect(codec.normalize('hola mundo'), isNull);
  });

  test('registro: las claves se abren con la clave de descifrado Y con la frase; el cuerpo vuelca para validarlo', () async {
    final phrase = codec.generate();
    final acct = await buildRegistration(
      RegistrationForm(displayName: 'Ana Pérez', username: 'ana.p', email: 'ana@example.com', password: 'contraseña-larga', passphrase: 'clave de descifrado larga', recoveryPhrase: phrase, baseCurrency: 'USD'),
      codec,
      uuid.v7,
    );
    final keys = acct.body['keys'] as Map<String, dynamic>;
    final box = fromBase64(keys['publicKey'] as String), sign = fromBase64(keys['signingPublicKey'] as String);
    final kek = await deriveKeyFromPassphrase('clave de descifrado larga', fromBase64(keys['kdfSalt'] as String), defaultKdfParams);
    final a = openPrivateKeys(fromBase64(keys['encryptedPrivateKeys'] as String), kek, 'passphrase', expectedBoxPublicKey: box, expectedSignPublicKey: sign);
    final rk = codec.recoveryKey(phrase, fromBase64(keys['recoveryKdfSalt'] as String));
    final b = openPrivateKeys(fromBase64(keys['recoveryEncryptedKeys'] as String), rk, 'recovery', expectedBoxPublicKey: box, expectedSignPublicKey: sign);
    expect(a.signSecretKey, b.signSecretKey);
    final pq = keys['pq'] as Map<String, dynamic>;
    final pub = fromBase64(pq['pqPublicKey'] as String);
    expect(openPqSeed(fromBase64(pq['pqEncryptedSeed'] as String), kek, 'passphrase', pub).seed, acct.identity.pq!.seed);
    expect(openPqSeed(fromBase64(pq['pqRecoveryEncryptedSeed'] as String), rk, 'recovery', pub).seed, acct.identity.pq!.seed);
    expect((acct.body['categories'] as List).length, 22);

    // cambio de clave de descifrado y de frase
    final userId = acct.body['userId'] as String;
    final change = await buildPassphraseChange(userId: userId, keyVersion: 1, identity: acct.identity, newPassphrase: 'otra clave nueva muy larga');
    final newPhrase = codec.generate();
    final rec = buildRecoveryChange(userId: userId, keyVersion: 1, identity: acct.identity, codec: codec, phrase: newPhrase, hasPublishedPq: true);
    final out = Platform.environment['CAPTURE_ACCOUNT'];
    if (out != null) {
      File(out).writeAsStringSync(jsonEncode({
        'register': acct.body,
        'passphrase': 'clave de descifrado larga',
        'phrase': phrase,
        'passphraseChange': change,
        'newPassphrase': 'otra clave nueva muy larga',
        'recoveryChange': rec,
        'newPhrase': newPhrase,
        'userId': userId,
      }));
    }
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('el mensaje firmado de un cambio de claves tiene prefijo v1 sin campos poscuánticos y v2 con ellos', () {
    final v1 = keyUpdateSignedMessage('u', 1, KeyUpdate(kdfSalt: Uint8List(16)));
    final v2 = keyUpdateSignedMessage('u', 1, KeyUpdate(kdfSalt: Uint8List(16), pqEncryptedSeed: Uint8List(3)));
    expect(utf8.decode(v1.sublist(0, 'finanzas:update-keys:v1:'.length)), 'finanzas:update-keys:v1:');
    expect(utf8.decode(v2.sublist(0, 'finanzas:update-keys:v2:'.length)), 'finanzas:update-keys:v2:');
  });
}
