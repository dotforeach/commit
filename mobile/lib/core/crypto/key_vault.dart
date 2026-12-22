import 'dart:typed_data';

import 'package:hashlib/hashlib.dart' show Blake2b;
import 'package:hashlib/random.dart' show randomBytes;

import '../api/me.dart';
import 'aead.dart';
import 'b64.dart';
import 'identity.dart';
import 'kdf.dart';
import 'direct_key.dart';
import 'key_setup.dart';
import 'recovery_phrase.dart';
import 'member_key.dart';
import 'pq.dart';
import 'sealed_box.dart';

class WrongRecoveryPhraseException implements Exception {
  const WrongRecoveryPhraseException();
  @override
  String toString() => 'Esa frase de recuperación no corresponde a tu cuenta';
}

class WrongPassphraseException implements Exception {
  const WrongPassphraseException();
  @override
  String toString() => 'Clave de descifrado incorrecta';
}

/// Bóveda de claves en memoria. Nada se guarda en disco: al bloquear o cerrar sesión se borra y hay
/// que volver a ingresar la clave de descifrado (Argon2id). Equivale a `KeyVaultService` de la web.
/// Datos públicos de una persona a la que se le entrega la clave de un hogar.
class WrapRecipient {
  const WrapRecipient({required this.userId, required this.publicKey, required this.signingPublicKey, required this.userKeyVersion, this.pqPublicKey, this.pqPublicKeySignature, this.pqComplete = false});
  final String userId;
  final Uint8List publicKey;
  final Uint8List signingPublicKey;
  final int userKeyVersion;
  final Uint8List? pqPublicKey;
  final Uint8List? pqPublicKeySignature;
  final bool pqComplete;
}

/// La clave X-Wing de otra persona solo se usa si la firmó su Ed25519.
class UnverifiedPqKeyException implements Exception {
  const UnverifiedPqKeyException();
  @override
  String toString() => 'La clave poscuántica de esa persona no está firmada por ella';
}

/// Huella de las claves públicas: BLAKE2b-128 de (X25519 ‖ Ed25519) en 8 grupos de 4, para compararla por otro medio.
String keyFingerprint(Uint8List publicKey, Uint8List signingPublicKey) {
  final hex = Blake2b(16).convert(concatBytes([publicKey, signingPublicKey])).hex().toUpperCase();
  return [for (var i = 0; i < hex.length; i += 4) hex.substring(i, i + 4)].join(' ');
}

class KeyVault {
  Identity? _identity;
  Map<String, Map<int, Uint8List>> _householdKeys = {};

  bool get isUnlocked => _identity != null;

  /// Abre las claves privadas (y la semilla X-Wing) con la clave de descifrado y las claves de hogar.
  /// Devuelve la KEK derivada, por si la persona activa el desbloqueo biométrico.
  Future<Uint8List> unlockWithPassphrase(Me me, String passphrase) async {
    final kek = await deriveKeyFromPassphrase(passphrase, fromBase64(me.keys.kdfSalt), me.keys.kdfParams);
    unlockWithKek(me, kek);
    return kek;
  }

  /// Igual, con la KEK ya derivada (guardada en el llavero y liberada por la huella o el rostro).
  void unlockWithKek(Me me, Uint8List kek) {
    final Identity identity;
    try {
      identity = openPrivateKeys(
        fromBase64(me.keys.encryptedPrivateKeys),
        kek,
        'passphrase',
        expectedBoxPublicKey: fromBase64(me.keys.publicKey),
        expectedSignPublicKey: fromBase64(me.keys.signingPublicKey),
      );
    } on CryptoException {
      throw const WrongPassphraseException();
    }
    if (me.keys.pqEncryptedSeed != null && me.keys.pqPublicKey != null) {
      identity.pq = openPqSeed(fromBase64(me.keys.pqEncryptedSeed!), kek, 'passphrase', _verifiedOwnPqKey(me, identity));
    } else {
      // Cuenta anterior a la migración: se crea la clave X-Wing y se deja armado el pedido para publicarla.
      final seed = Uint8List.fromList(randomBytes(pqSeedBytes));
      identity.pq = PqKeys(seed: seed, publicKey: pqPublicKey(seed));
      _pendingEnrollment = signedKeyUpdate(
        identity,
        me.user.id,
        me.keys.keyVersion,
        KeyUpdate(pqPublicKey: identity.pq!.publicKey, pqPublicKeySignature: signPqPublicKey(identity, me.user.id, me.keys.keyVersion, identity.pq!.publicKey), pqEncryptedSeed: sealPqSeed(seed, kek, 'passphrase')),
      );
    }
    unlockWithIdentity(me, identity);
  }

  /// Mi clave X-Wing publicada, verificada con MI Ed25519 (no confío en lo que diga el servidor).
  Uint8List _verifiedOwnPqKey(Me me, Identity identity) {
    final published = fromBase64(me.keys.pqPublicKey!);
    final ok = verifyPqPublicKey(
      userId: me.user.id,
      keyVersion: me.keys.keyVersion,
      publicKey: published,
      signature: fromBase64(me.keys.pqPublicKeySignature ?? ''),
      signPublicKey: identity.signPublicKey,
    );
    if (!ok) throw const CryptoException('Mi clave poscuántica no está firmada por mí');
    return published;
  }

  /// Abre las claves privadas con la frase de recuperación (sin desbloquear la bóveda).
  Identity openWithRecoveryPhrase(Me me, RecoveryPhrase codec, List<String> phrase) {
    final saltB64 = me.keys.recoveryKdfSalt, blobB64 = me.keys.recoveryEncryptedKeys;
    if (saltB64 == null || blobB64 == null) throw const WrongRecoveryPhraseException();
    final rk = codec.recoveryKey(phrase, fromBase64(saltB64));
    final Identity identity;
    try {
      identity = openPrivateKeys(fromBase64(blobB64), rk, 'recovery', expectedBoxPublicKey: fromBase64(me.keys.publicKey), expectedSignPublicKey: fromBase64(me.keys.signingPublicKey));
    } on CryptoException {
      throw const WrongRecoveryPhraseException();
    }
    if (me.keys.pqRecoveryEncryptedSeed != null && me.keys.pqPublicKey != null) {
      identity.pq = openPqSeed(fromBase64(me.keys.pqRecoveryEncryptedSeed!), rk, 'recovery', _verifiedOwnPqKey(me, identity));
    }
    return identity;
  }

  /// Desbloquea con las claves ya abiertas (tras registrarse o recuperar con la frase).
  void unlockWithIdentity(Me me, Identity identity) {
    _loadHouseholdKeys(me, identity);
    _identity = identity;
    _pqPublished = _isPublished(me, identity);
  }

  Map<String, dynamic>? _pendingEnrollment;
  bool _pqPublished = false;

  bool _isPublished(Me me, Identity i) => i.pq != null && me.keys.pqPublicKey != null && bytesEqual(i.pq!.publicKey, fromBase64(me.keys.pqPublicKey!));

  /// Pedido pendiente para publicar la clave poscuántica (una sola vez).
  Map<String, dynamic>? takePendingEnrollment() {
    final r = _pendingEnrollment;
    _pendingEnrollment = null;
    return r;
  }

  /// Vuelve a envolver, para mí, las claves de hogar que todavía no tienen el formato poscuántico. Mientras la
  /// frase no selle la semilla, también el clásico (si recupero con la frase, solo tendría X25519).
  List<Map<String, dynamic>> ownRewraps(Me me) {
    final i = _requireIdentity();
    if (i.pq == null || !_isPublished(me, i)) return const [];
    final complete = me.keys.pqRecoveryEncryptedSeed != null;
    final items = <Map<String, dynamic>>[];
    for (final h in me.households) {
      if (!h.isActive) continue;
      for (final mk in h.memberKeys) {
        if (mk.wrappedKeyPq != null && (complete || mk.wrappedKey != null)) continue;
        final key = _householdKeys[h.id]?[mk.version];
        if (key == null) continue;
        items.add({'householdId': h.id, 'version': mk.version, ..._wrapFor(h.id, mk.version, key, WrapRecipient(userId: me.user.id, publicKey: i.boxPublicKey, signingPublicKey: i.signPublicKey, userKeyVersion: me.keys.keyVersion, pqPublicKey: i.pq!.publicKey, pqComplete: complete))});
      }
    }
    return items;
  }

  /// Sella la semilla X-Wing también con la frase (completa la migración). Verifica antes que la frase abra las claves.
  Map<String, dynamic> buildPqRecoverySeal(Me me, RecoveryPhrase codec, List<String> phrase) {
    final i = _requireIdentity();
    if (i.pq == null) throw const CryptoException('Todavía no hay clave poscuántica');
    final saltB64 = me.keys.recoveryKdfSalt, blob = me.keys.recoveryEncryptedKeys;
    if (saltB64 == null || blob == null) throw const WrongRecoveryPhraseException();
    final rk = codec.recoveryKey(phrase, fromBase64(saltB64));
    try {
      openPrivateKeys(fromBase64(blob), rk, 'recovery', expectedBoxPublicKey: fromBase64(me.keys.publicKey), expectedSignPublicKey: fromBase64(me.keys.signingPublicKey));
    } on CryptoException {
      throw const WrongRecoveryPhraseException();
    }
    return signedKeyUpdate(i, me.user.id, me.keys.keyVersion, KeyUpdate(pqRecoveryEncryptedSeed: sealPqSeed(i.pq!.seed, rk, 'recovery')));
  }

  /// Mis claves abiertas (para firmar un cambio de claves).
  Identity get identity => _requireIdentity();

  void _loadHouseholdKeys(Me me, Identity identity) {
    final keys = <String, Map<int, Uint8List>>{};
    for (final household in me.households) {
      if (!household.isActive) continue;
      final versions = <int, Uint8List>{};
      for (final mk in household.memberKeys) {
        // Si la envolví yo, confío en MI clave pública; si no, en la que informa el servidor.
        final Uint8List? signer = mk.wrappedById == me.user.id
            ? identity.signPublicKey
            : mk.wrappedBySigningPublicKey != null
                ? fromBase64(mk.wrappedBySigningPublicKey!)
                : null;
        if (signer == null) continue;
        Uint8List? key;
        if (mk.wrappedKeyPq != null && mk.signaturePq != null && identity.pq != null) {
          key = unwrapHouseholdKeyPq(
            wrappedKeyPq: fromBase64(mk.wrappedKeyPq!),
            signaturePq: fromBase64(mk.signaturePq!),
            householdId: household.id,
            version: mk.version,
            userId: me.user.id,
            signerPublicKey: signer,
            identity: identity,
          );
        } else if (mk.wrappedKey != null && mk.signature != null) {
          key = unwrapHouseholdKey(
            wrappedKey: fromBase64(mk.wrappedKey!),
            signature: fromBase64(mk.signature!),
            householdId: household.id,
            version: mk.version,
            userId: me.user.id,
            signerPublicKey: signer,
            identity: identity,
          );
        }
        if (key != null) versions[mk.version] = key;
      }
      keys[household.id] = versions;
    }
    _householdKeys = keys;
  }

  Uint8List householdKey(String householdId, int version) {
    final key = _householdKeys[householdId]?[version];
    if (key == null) throw const CryptoException('No tienes acceso a la clave de este hogar');
    return key;
  }

  Identity _requireIdentity() => _identity ?? (throw const CryptoException('La bóveda está bloqueada'));

  /// Mi huella (para que otro miembro la verifique antes de darme acceso).
  String? get myFingerprint {
    final i = _identity;
    return i == null ? null : keyFingerprint(i.boxPublicKey, i.signPublicKey);
  }

  /// Vuelve a abrir las claves de los hogares (tras una rotación o al recibir acceso a uno nuevo).
  void reloadHouseholdKeys(Me me) {
    final i = _identity;
    if (i != null) {
      _loadHouseholdKeys(me, i);
      _pqPublished = _isPublished(me, i);
    }
  }

  WrapRecipient _checked(WrapRecipient r) {
    if (r.pqPublicKey != null) {
      final ok = verifyPqPublicKey(userId: r.userId, keyVersion: r.userKeyVersion, publicKey: r.pqPublicKey!, signature: r.pqPublicKeySignature ?? Uint8List(0), signPublicKey: r.signingPublicKey);
      if (!ok) throw const UnverifiedPqKeyException();
    } else if (r.pqComplete) {
      throw const UnverifiedPqKeyException();
    }
    return r;
  }

  Map<String, dynamic> _wrapFor(String householdId, int version, Uint8List householdKey, WrapRecipient r) {
    final me = _requireIdentity();
    final out = <String, dynamic>{};
    if (!r.pqComplete) {
      final w = wrapHouseholdKey(householdKey: householdKey, householdId: householdId, version: version, recipientUserId: r.userId, recipientPublicKey: r.publicKey, signer: me);
      out['wrappedKey'] = toBase64(w.wrappedKey);
      out['signature'] = toBase64(w.signature);
    }
    if (r.pqPublicKey != null) {
      final w = wrapHouseholdKeyPq(householdKey: householdKey, householdId: householdId, version: version, recipientUserId: r.userId, recipientPqPublicKey: r.pqPublicKey!, signer: me);
      out['wrappedKeyPq'] = toBase64(w.wrappedKeyPq);
      out['signaturePq'] = toBase64(w.signaturePq);
    }
    return out;
  }

  /// Envuelve TODAS las versiones de la clave de un hogar para otra persona, firmadas por mí.
  List<Map<String, dynamic>> wrapAllVersionsFor(String householdId, WrapRecipient recipient) {
    final versions = _householdKeys[householdId];
    if (versions == null || versions.isEmpty) throw const CryptoException('No tengo las claves de este hogar');
    final r = _checked(recipient);
    return [for (final e in versions.entries) {'version': e.key, ..._wrapFor(householdId, e.key, e.value, r)}];
  }

  /// Genera la versión nueva de la clave del hogar y la envuelve para cada miembro activo.
  Map<String, dynamic> rotationFor(String householdId, int version, List<WrapRecipient> members) {
    final key = Uint8List.fromList(randomBytes(32));
    try {
      return {
        'version': version,
        'memberKeys': [for (final m in members) {'userId': m.userId, ..._wrapFor(householdId, version, key, _checked(m))}],
      };
    } finally {
      key.fillRange(0, key.length, 0);
    }
  }

  /// Abre algo sellado para mí: con X-Wing (si se selló con mi clave poscuántica, con ese AAD) o con
  /// crypto_box_seal. Se prueba X-Wing y, si su autenticación falla, el formato clásico.
  Uint8List openSealed(Uint8List sealed, {String? pqAad}) {
    final i = _requireIdentity();
    if (i.pq != null && pqAad != null && sealed.isNotEmpty && sealed[0] == 0x02) {
      try {
        return pqOpen(sealed, i.pq!.seed, pqAad);
      } catch (_) {
        // no era X-Wing: sigue con el formato clásico
      }
    }
    return boxSealOpen(sealed, i.boxPublicKey, i.boxSecretKey);
  }

  /// Puedo usar claves de conversación X-Wing: tengo mi clave poscuántica.
  bool get canUseDirectKeys => _identity?.pq != null && _pqPublished;

  /// Cifra para otra persona con crypto_box (mi clave privada + su clave pública).
  Uint8List boxFor(Uint8List peerPublicKey, Uint8List plaintext) => boxEasy(plaintext, peerPublicKey, _requireIdentity().boxSecretKey);

  /// Abre algo cifrado con [boxFor] entre esta persona y yo (lo haya enviado cualquiera de las dos).
  Uint8List boxOpenFrom(Uint8List peerPublicKey, Uint8List blob) => boxOpen(blob, peerPublicKey, _requireIdentity().boxSecretKey);

  /// Crea la clave de una conversación privada y la envuelve para mí y para la otra persona (con su
  /// clave X-Wing verificada con su Ed25519). Devuelve la clave y el cuerpo del alta.
  ({Uint8List key, Map<String, dynamic> body}) newDirectKey(String householdId, String myId, WrapRecipient peer) {
    final me = _requireIdentity();
    final myPq = me.pq ?? (throw const CryptoException('Sin clave poscuántica'));
    final r = _checked(peer);
    final peerPq = r.pqPublicKey ?? (throw const CryptoException('Esa persona todavía no tiene clave poscuántica'));
    final key = Uint8List.fromList(randomBytes(32));
    Map<String, String> b(({Uint8List wrappedKeyPq, Uint8List signaturePq}) w) => {'wrappedKeyPq': toBase64(w.wrappedKeyPq), 'signaturePq': toBase64(w.signaturePq)};
    final mine = wrapDirectKey(key: key, householdId: householdId, userId: myId, peerId: peer.userId, recipientPqPublicKey: myPq.publicKey, signer: me);
    final theirs = wrapDirectKey(key: key, householdId: householdId, userId: peer.userId, peerId: myId, recipientPqPublicKey: peerPq, signer: me);
    return (key: key, body: {'mine': b(mine), 'peer': b(theirs)});
  }

  /// Abre mi copia de la clave de una conversación (firmada por mí o por la otra persona).
  Uint8List openDirectKeyCopy(String householdId, String myId, String peerId, Uint8List peerSigningPublicKey, {required String wrappedKeyPq, required String signaturePq, required String createdById}) {
    final me = _requireIdentity();
    final signer = createdById == myId ? me.signPublicKey : (createdById == peerId ? peerSigningPublicKey : null);
    if (signer == null) throw const CryptoException('La clave de la conversación la creó otra persona');
    return openDirectKey(wrappedKeyPq: fromBase64(wrappedKeyPq), signaturePq: fromBase64(signaturePq), householdId: householdId, userId: myId, peerId: peerId, signerPublicKey: signer, identity: me);
  }

  void lock() {
    for (final versions in _householdKeys.values) {
      for (final k in versions.values) {
        k.fillRange(0, k.length, 0);
      }
    }
    final id = _identity;
    if (id != null) {
      id.boxSecretKey.fillRange(0, id.boxSecretKey.length, 0);
      id.signSecretKey.fillRange(0, id.signSecretKey.length, 0);
      id.pq?.seed.fillRange(0, id.pq!.seed.length, 0);
    }
    _householdKeys = {};
    _identity = null;
  }
}
