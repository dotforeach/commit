// Entregar la clave de un hogar: lo que envuelve la app lo tiene que abrir la web. Con CAPTURE_WRAP=ruta
// se vuelcan los envoltorios y las claves del destinatario para verificarlos con libsodium y
// @noble/post-quantum (ver tool/verify_wraps.mjs).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:cipherlib/cipherlib.dart';
import 'package:commit_mobile/core/api/me.dart';
import 'package:commit_mobile/core/crypto/aead.dart';
import 'package:commit_mobile/core/crypto/b64.dart';
import 'package:commit_mobile/data/messages.dart';
import 'package:commit_mobile/core/crypto/key_vault.dart';
import 'package:commit_mobile/core/crypto/member_key.dart';
import 'package:commit_mobile/core/crypto/pq.dart';
import 'package:commit_mobile/core/crypto/direct_key.dart';
import 'package:commit_mobile/core/crypto/identity.dart';
import 'package:commit_mobile/core/crypto/sealed_box.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hashlib/random.dart';

void main() {
  final fx = jsonDecode(File('test/fixtures/crypto_fixture.json').readAsStringSync()) as Map<String, dynamic>;
  final hid = fx['householdId'] as String;
  late KeyVault vault;
  late Me me;

  setUpAll(() async {
    final wrap = fx['wrap'] as Map<String, dynamic>;
    me = Me.fromJson({
      'user': {'id': fx['userId'], 'email': 'a@b.c', 'displayName': 'Ana', 'username': null, 'defaultHouseholdId': hid},
      'keys': (fx['me'] as Map)['keys'],
      'households': [
        {
          'id': hid, 'baseCurrency': 'USD', 'isPersonal': false, 'currentKeyVersion': 1, 'payload': '', 'keyVersion': 1, 'role': 'OWNER', 'status': 'ACTIVE',
          'memberKeys': [{'version': 1, 'wrappedKey': null, 'signature': null, 'wrappedKeyPq': wrap['wrappedKeyPq'], 'signaturePq': wrap['signaturePq'], 'wrappedById': fx['userId'], 'wrappedBySigningPublicKey': null}],
        }
      ],
    });
    vault = KeyVault();
    await vault.unlockWithPassphrase(me, fx['passphrase'] as String);
  });

  const peerId = '0198a1b2-0000-7000-8000-0000000000f1';
  final boxSeed = Uint8List.fromList(randomBytes(32));
  final signSeed = Uint8List.fromList(randomBytes(32));
  final pqSeed = Uint8List.fromList(randomBytes(32));
  final boxPub = Uint8List.fromList(const X25519().keygen(seed: boxSeed).publicKey);
  final signPub = Uint8List.fromList(const Ed25519().publicKey(signSeed));
  final pqPub = pqPublicKey(pqSeed);
  final pqSig = Uint8List.fromList(const Ed25519().sign(signSeed, pqKeySignedMessage(peerId, 1, pqPub)));

  WrapRecipient recipient({bool pq = true, bool pqComplete = false, Uint8List? sig}) => WrapRecipient(
        userId: peerId, publicKey: boxPub, signingPublicKey: signPub, userKeyVersion: 1,
        pqPublicKey: pq ? pqPub : null, pqPublicKeySignature: pq ? (sig ?? pqSig) : null, pqComplete: pqComplete,
      );

  test('el destinatario abre lo que envuelve la app (clásico y poscuántico), verificando la firma', () {
    final wraps = vault.wrapAllVersionsFor(hid, recipient());
    expect(wraps.single['version'], 1);
    final mySign = fromBase64(((fx['me'] as Map)['keys'] as Map)['signingPublicKey'] as String);
    final ident = Identity(boxPublicKey: boxPub, boxSecretKey: boxSeed, signPublicKey: signPub, signSecretKey: Uint8List(64), pq: PqKeys(seed: pqSeed, publicKey: pqPub));
    final classic = unwrapHouseholdKey(wrappedKey: fromBase64(wraps.single['wrappedKey'] as String), signature: fromBase64(wraps.single['signature'] as String), householdId: hid, version: 1, userId: peerId, signerPublicKey: mySign, identity: ident);
    final post = unwrapHouseholdKeyPq(wrappedKeyPq: fromBase64(wraps.single['wrappedKeyPq'] as String), signaturePq: fromBase64(wraps.single['signaturePq'] as String), householdId: hid, version: 1, userId: peerId, signerPublicKey: mySign, identity: ident);
    expect(toBase64(classic), fx['householdKey']);
    expect(toBase64(post), fx['householdKey']);

    // Conversación privada: clave X-Wing para las dos personas + un mensaje cifrado con ella (y uno clásico).
    final made = vault.newDirectKey(hid, fx['userId'] as String, recipient());
    final msgId = '0198a1b2-0000-7000-8000-0000000000a9';
    final blob = aeadEncrypt(utf8.encode(jsonEncode(envelope(msgId, fx['userId'] as String, peerId, 'hola ñandú'))), made.key, directAad(msgId, hid));
    final classicBlob = vault.boxFor(boxPub, utf8.encode('clásico'));
    final out = Platform.environment['CAPTURE_WRAP'];
    if (out != null) {
      File(out).writeAsStringSync(jsonEncode({
        'householdId': hid, 'version': 1, 'userId': peerId, 'myUserId': fx['userId'], 'householdKey': fx['householdKey'], 'signerSignPublicKey': ((fx['me'] as Map)['keys'] as Map)['signingPublicKey'],
        'myFingerprint': vault.myFingerprint, 'myBoxPublicKey': ((fx['me'] as Map)['keys'] as Map)['publicKey'], 'boxPublicKey': toBase64(boxPub), 'boxSecretKey': toBase64(boxSeed), 'pqSeed': toBase64(pqSeed), 'wraps': wraps.single, 'direct': {'body': made.body, 'key': toBase64(made.key), 'msgId': msgId, 'message': toBase64(blob), 'classic': toBase64(classicBlob)},
      }));
    }
  });

  test('una clave X-Wing no firmada por su dueño se rechaza', () {
    final other = Uint8List.fromList(List.of(pqSig)..[0] ^= 1);
    expect(() => vault.wrapAllVersionsFor(hid, recipient(sig: other)), throwsA(isA<UnverifiedPqKeyException>()));
    expect(() => vault.wrapAllVersionsFor(hid, recipient(pq: false, pqComplete: true)), throwsA(isA<UnverifiedPqKeyException>()));
  });

  test('solo poscuántico si la persona ya migró; rotación = versión nueva para cada miembro', () {
    final w = vault.wrapAllVersionsFor(hid, recipient(pqComplete: true)).single;
    expect(w.containsKey('wrappedKey'), false);
    expect(w['wrappedKeyPq'], isNotNull);
    final rot = vault.rotationFor(hid, 2, [recipient(), recipient(pq: false)]);
    expect(rot['version'], 2);
    final keys = (rot['memberKeys'] as List).cast<Map<String, dynamic>>();
    expect(keys.length, 2);
    expect(keys[1].containsKey('wrappedKeyPq'), false);
  });

  test('huella: BLAKE2b-128 en 8 grupos de 4', () {
    final f = vault.myFingerprint!;
    expect(RegExp(r'^([0-9A-F]{4} ){7}[0-9A-F]{4}$').hasMatch(f), true);
    expect(boxSeal(Uint8List.fromList([1, 2, 3]), boxPub).length, 32 + 16 + 3);
  });

  test('mensajes: el sobre ata el texto a su ID y a quién lo envía', () {
    final e = envelope('m1', 'a', 'b', 'hola');
    expect(checkEnvelope(e, id: 'm1', senderId: 'a', recipientId: 'b'), 'hola');
    expect(checkEnvelope(e, id: 'm2', senderId: 'a', recipientId: 'b'), isNull); // reusado en otro mensaje
    expect(checkEnvelope(e, id: 'm1', senderId: 'x', recipientId: 'b'), isNull); // suplantado
    expect(checkEnvelope(e, id: 'm1', senderId: 'a', recipientId: 'c'), isNull); // otra conversación
    expect(cleanText('  hola\r\n '), 'hola');
    expect(cleanText('x' * 5000).length, 4000);
  });

  test('clave de conversación: yo abro mi copia y la otra persona abre la suya', () {
    final made = vault.newDirectKey(hid, fx['userId'] as String, recipient());
    final mySign = fromBase64(((fx['me'] as Map)['keys'] as Map)['signingPublicKey'] as String);
    final peerCopy = made.body['peer'] as Map<String, String>;
    final ident = Identity(boxPublicKey: boxPub, boxSecretKey: boxSeed, signPublicKey: signPub, signSecretKey: Uint8List(64), pq: PqKeys(seed: pqSeed, publicKey: pqPub));
    final opened = openDirectKey(wrappedKeyPq: fromBase64(peerCopy['wrappedKeyPq']!), signaturePq: fromBase64(peerCopy['signaturePq']!), householdId: hid, userId: peerId, peerId: fx['userId'] as String, signerPublicKey: mySign, identity: ident);
    expect(opened, made.key);
    // la copia de otra persona no se abre con mis datos
    expect(() => openDirectKey(wrappedKeyPq: fromBase64(peerCopy['wrappedKeyPq']!), signaturePq: fromBase64(peerCopy['signaturePq']!), householdId: hid, userId: peerId, peerId: 'otro', signerPublicKey: mySign, identity: ident), throwsA(isA<CryptoException>()));
  });
}
