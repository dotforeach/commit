import '../crypto/kdf.dart';

/// Contratos de `GET /api/me`. Los bytes viajan en base64 estándar.
class MeUser {
  MeUser.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        email = j['email'] as String,
        displayName = j['displayName'] as String,
        username = j['username'] as String?,
        defaultHouseholdId = j['defaultHouseholdId'] as String?;
  final String id;
  final String email;
  final String displayName;
  final String? username;
  final String? defaultHouseholdId;
}

class MeKeys {
  MeKeys.fromJson(Map<String, dynamic> j)
      : keyVersion = (j['keyVersion'] as num).toInt(),
        publicKey = j['publicKey'] as String,
        signingPublicKey = j['signingPublicKey'] as String,
        encryptedPrivateKeys = j['encryptedPrivateKeys'] as String,
        kdfSalt = j['kdfSalt'] as String,
        kdfParams = KdfParams.fromJson(j['kdfParams'] as Map<String, dynamic>),
        pqPublicKey = j['pqPublicKey'] as String?,
        pqPublicKeySignature = j['pqPublicKeySignature'] as String?,
        pqEncryptedSeed = j['pqEncryptedSeed'] as String?,
        recoveryEncryptedKeys = j['recoveryEncryptedKeys'] as String?,
        recoveryKdfSalt = j['recoveryKdfSalt'] as String?,
        pqRecoveryEncryptedSeed = j['pqRecoveryEncryptedSeed'] as String?;
  final int keyVersion;
  final String publicKey;
  final String signingPublicKey;
  final String encryptedPrivateKeys;
  final String kdfSalt;
  final KdfParams kdfParams;
  final String? pqPublicKey;
  final String? pqPublicKeySignature;
  final String? pqEncryptedSeed;
  final String? recoveryEncryptedKeys;
  final String? recoveryKdfSalt;
  final String? pqRecoveryEncryptedSeed;
}

class MemberKey {
  MemberKey.fromJson(Map<String, dynamic> j)
      : version = (j['version'] as num).toInt(),
        wrappedKey = j['wrappedKey'] as String?,
        signature = j['signature'] as String?,
        wrappedKeyPq = j['wrappedKeyPq'] as String?,
        signaturePq = j['signaturePq'] as String?,
        wrappedById = j['wrappedById'] as String,
        wrappedBySigningPublicKey = j['wrappedBySigningPublicKey'] as String?;
  final int version;
  final String? wrappedKey;
  final String? signature;
  final String? wrappedKeyPq;
  final String? signaturePq;
  final String wrappedById;
  final String? wrappedBySigningPublicKey;
}

class MeHousehold {
  MeHousehold.fromJson(Map<String, dynamic> j)
      : id = j['id'] as String,
        baseCurrency = j['baseCurrency'] as String,
        isPersonal = j['isPersonal'] as bool,
        currentKeyVersion = (j['currentKeyVersion'] as num).toInt(),
        payload = j['payload'] as String,
        keyVersion = (j['keyVersion'] as num).toInt(),
        role = j['role'] as String,
        status = j['status'] as String,
        usdRateType = (j['usdRateType'] as String?) ?? 'mep',
        currentKeyPqOnly = j['currentKeyPqOnly'] as bool? ?? false,
        memberKeys = [for (final m in j['memberKeys'] as List) MemberKey.fromJson(m as Map<String, dynamic>)];
  final String id;
  final String baseCurrency;
  final bool isPersonal;
  final int currentKeyVersion;
  final String payload;
  final int keyVersion;
  final String role;
  final String status;
  final String usdRateType;
  final bool currentKeyPqOnly;
  final List<MemberKey> memberKeys;

  bool get isActive => status == 'ACTIVE';
  bool get canWrite => role != 'VIEWER';
}

class Me {
  Me.fromJson(Map<String, dynamic> j)
      : user = MeUser.fromJson(j['user'] as Map<String, dynamic>),
        keys = MeKeys.fromJson(j['keys'] as Map<String, dynamic>),
        households = [for (final h in j['households'] as List) MeHousehold.fromJson(h as Map<String, dynamic>)];
  final MeUser user;
  final MeKeys keys;
  final List<MeHousehold> households;

  /// Hogar activo: el elegido por la persona, o el personal, o el primero con acceso.
  MeHousehold? get activeHousehold {
    final active = households.where((h) => h.isActive).toList();
    for (final h in active) {
      if (h.id == user.defaultHouseholdId) return h;
    }
    for (final h in active) {
      if (h.isPersonal) return h;
    }
    return active.isEmpty ? null : active.first;
  }
}
