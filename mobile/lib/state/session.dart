import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

import '../data/ai/ai_settings.dart';
import '../data/ai/usage.dart';
import '../core/api/api_client.dart';
import '../core/api/me.dart';
import 'package:uuid/uuid.dart';

import '../core/crypto/aead.dart';
import '../core/crypto/b64.dart';
import '../core/crypto/identity.dart';
import '../core/crypto/kdf.dart';
import '../core/crypto/key_setup.dart';
import '../core/crypto/recovery_phrase.dart';
import '../core/crypto/key_vault.dart';
import '../data/household_repository.dart' show Member;
import 'profile.dart' show ProfileStore;
import 'settings.dart';

enum SessionStatus { booting, signedOut, locked, unlocked }

class SessionState {
  const SessionState(this.status, {this.me});
  final SessionStatus status;
  final Me? me;
}

final apiClientProvider = Provider<ApiClient>((ref) => ApiClient());
final vaultProvider = Provider<KeyVault>((ref) => KeyVault());

/// KEK guardada en el llavero del sistema, liberada solo tras la huella/rostro del dispositivo.
class BiometricStore {
  BiometricStore({FlutterSecureStorage? storage, LocalAuthentication? auth})
      : _s = storage ?? const FlutterSecureStorage(),
        _auth = auth ?? LocalAuthentication();
  final FlutterSecureStorage _s;
  final LocalAuthentication _auth;

  String _key(String userId) => 'commit.kek.$userId';

  Future<bool> get available async {
    try {
      return await _auth.isDeviceSupported() && await _auth.canCheckBiometrics;
    } catch (_) {
      return false;
    }
  }

  Future<bool> authenticate(String reason) async {
    try {
      return await _auth.authenticate(localizedReason: reason, biometricOnly: false);
    } catch (_) {
      return false;
    }
  }

  Future<void> save(String userId, Uint8List kek) => _s.write(key: _key(userId), value: toBase64(kek));
  Future<void> forget(String userId) => _s.delete(key: _key(userId));
  Future<bool> has(String userId) async => await _s.read(key: _key(userId)) != null;
  Future<Uint8List?> read(String userId) async {
    final v = await _s.read(key: _key(userId));
    return v == null ? null : fromBase64(v);
  }
}

final biometricStoreProvider = Provider<BiometricStore>((ref) => BiometricStore());

/// Sesión: inicio de sesión (contraseña) → bloqueada → desbloqueada (clave de descifrado).
class SessionNotifier extends Notifier<SessionState> {
  late final ApiClient _api = ref.read(apiClientProvider);
  late final KeyVault _vault = ref.read(vaultProvider);

  @override
  SessionState build() {
    _api.onSessionExpired = () {
      _vault.lock();
      state = const SessionState(SessionStatus.signedOut);
    };
    return const SessionState(SessionStatus.booting);
  }

  Future<Me> _loadMe() async => Me.fromJson(await _api.get('/api/me') as Map<String, dynamic>);

  /// Al abrir la app: si la cookie de refresco sigue vigente, se pide solo la clave de descifrado.
  Future<void> bootstrap() async {
    if (state.status != SessionStatus.booting) return;
    try {
      if (await _api.refresh()) {
        state = SessionState(SessionStatus.locked, me: await _loadMe());
        return;
      }
    } on ApiException {
      // sin conexión o servidor caído: se muestra el inicio de sesión
    }
    state = const SessionState(SessionStatus.signedOut);
  }

  Future<void> login(String email, String password) async {
    await _api.login(email.trim().toLowerCase(), password);
    state = SessionState(SessionStatus.locked, me: await _loadMe());
  }

  /// Crea una cuenta nueva: genera las claves en el teléfono y deja la sesión desbloqueada.
  Future<void> register(RegistrationForm form, RecoveryPhrase codec) async {
    final acct = await buildRegistration(form, codec, () => const Uuid().v7());
    await _api.register(acct.body);
    final me = await _loadMe();
    _vault.unlockWithIdentity(me, acct.identity);
    state = SessionState(SessionStatus.unlocked, me: me);
  }

  /// Recuperación: abre las claves con la frase (todavía bloqueada) y devuelve la identidad.
  Identity openWithRecoveryPhrase(RecoveryPhrase codec, List<String> phrase) => _vault.openWithRecoveryPhrase(state.me!, codec, phrase);

  /// Cierra la recuperación: protege las claves con una clave de descifrado nueva y desbloquea.
  Future<void> finishRecovery(Identity identity, String newPassphrase) async {
    final me = state.me!;
    await _api.put('/api/me/keys', await buildPassphraseChange(userId: me.user.id, keyVersion: me.keys.keyVersion, identity: identity, newPassphrase: newPassphrase));
    final fresh = await _loadMe();
    await ref.read(biometricStoreProvider).forget(me.user.id);
    _vault.unlockWithIdentity(fresh, identity);
    state = SessionState(SessionStatus.unlocked, me: fresh);
  }

  /// Cambia la clave de descifrado estando desbloqueado (pide la actual para confirmar).
  Future<void> changePassphrase(String current, String next) async {
    final me = state.me!;
    final kek = await deriveKeyFromPassphrase(current, fromBase64(me.keys.kdfSalt), me.keys.kdfParams);
    try {
      openPrivateKeys(fromBase64(me.keys.encryptedPrivateKeys), kek, 'passphrase', expectedBoxPublicKey: fromBase64(me.keys.publicKey), expectedSignPublicKey: fromBase64(me.keys.signingPublicKey));
    } on CryptoException {
      throw const WrongPassphraseException();
    }
    await _api.put('/api/me/keys', await buildPassphraseChange(userId: me.user.id, keyVersion: me.keys.keyVersion, identity: _vault.identity, newPassphrase: next));
    state = SessionState(SessionStatus.unlocked, me: await _loadMe());
    // La KEK guardada para la huella ya no sirve: se vuelve a pedir al activarla.
    await ref.read(biometricStoreProvider).forget(me.user.id);
    await ref.read(settingsProvider.notifier).setBiometricUnlock(false);
  }

  /// Migración poscuántica de una cuenta existente (idempotente; si algo falla se reintenta al próximo desbloqueo):
  /// 1) publicar la clave X-Wing; 2) volver a envolver mis claves de hogar; 3) rotar los hogares que administro
  /// cuando todos sus miembros completaron (el paso de la frase lo pide Ajustes → Seguridad).
  Future<void> migratePq() async {
    try {
      final enrollment = _vault.takePendingEnrollment();
      if (enrollment != null) await _api.put('/api/me/keys', enrollment);
      var me = enrollment != null ? await _loadMe() : state.me!;
      _vault.reloadHouseholdKeys(me);
      final items = _vault.ownRewraps(me);
      if (items.isNotEmpty) {
        await _api.put('/api/me/member-keys', {'items': items});
        me = await _loadMe();
        _vault.reloadHouseholdKeys(me);
      }
      if (me.keys.pqRecoveryEncryptedSeed != null) {
        var rotated = false;
        for (final h in me.households.where((h) => h.isActive && (h.role == 'OWNER' || h.role == 'ADMIN') && !h.currentKeyPqOnly)) {
          final res = await _api.get('/api/households/${h.id}/members') as Map<String, dynamic>;
          final active = [for (final j in (res['items'] as List).cast<Map<String, dynamic>>()) Member.fromJson(j)].where((m) => m.status == 'ACTIVE').toList();
          if (active.isEmpty || !active.every((m) => m.pqComplete)) continue;
          try {
            await _api.post('/api/households/${h.id}/keys/rotate', _vault.rotationFor(h.id, h.currentKeyVersion + 1, [for (final m in active) m.recipient]));
            rotated = true;
          } on ApiException catch (e) {
            if (e.statusCode != 409) rethrow; // otra persona administradora ya rotó
          }
        }
        if (rotated) me = await _loadMe();
      }
      _vault.reloadHouseholdKeys(me);
      if (state.status == SessionStatus.unlocked) state = SessionState(SessionStatus.unlocked, me: me);
    } catch (_) {
      // se reintenta en el próximo desbloqueo
    }
  }

  /// Estado de la migración: none (sin clave X-Wing), partial (falta sellarla con la frase) o complete.
  String get pqStatus {
    final k = state.me?.keys;
    if (k?.pqPublicKey == null) return 'none';
    return k!.pqRecoveryEncryptedSeed != null ? 'complete' : 'partial';
  }

  /// Paso 3: con la frase verificada, sella la semilla y completa la migración.
  Future<void> completeMigrationWithPhrase(RecoveryPhrase codec, List<String> phrase) async {
    final me = state.me!;
    await _api.put('/api/me/keys', _vault.buildPqRecoverySeal(me, codec, phrase));
    state = SessionState(SessionStatus.unlocked, me: await _loadMe());
    await migratePq();
  }

  /// Reemplaza la frase de recuperación por una nueva (la anterior deja de abrir las claves).
  Future<void> changeRecoveryPhrase(RecoveryPhrase codec, List<String> phrase) async {
    final me = state.me!;
    await _api.put('/api/me/keys', buildRecoveryChange(userId: me.user.id, keyVersion: me.keys.keyVersion, identity: _vault.identity, codec: codec, phrase: phrase, hasPublishedPq: me.keys.pqPublicKey != null));
    state = SessionState(SessionStatus.unlocked, me: await _loadMe());
    await migratePq();
  }

  Future<void> unlock(String passphrase) async {
    final me = state.me!;
    final kek = await _vault.unlockWithPassphrase(me, passphrase);
    if (ref.read(settingsProvider).biometricUnlock) await ref.read(biometricStoreProvider).save(me.user.id, kek);
    state = SessionState(SessionStatus.unlocked, me: me);
    unawaited(migratePq());
  }

  /// ¿Se puede desbloquear con huella/rostro? (activado y hay una KEK guardada)
  Future<bool> get canUnlockWithBiometrics async {
    final me = state.me;
    if (me == null || !ref.read(settingsProvider).biometricUnlock) return false;
    return ref.read(biometricStoreProvider).has(me.user.id);
  }

  Future<bool> unlockWithBiometrics() async {
    final me = state.me!;
    final store = ref.read(biometricStoreProvider);
    if (!await store.authenticate('Desbloquea Commit')) return false;
    final kek = await store.read(me.user.id);
    if (kek == null) return false;
    try {
      _vault.unlockWithKek(me, kek);
    } on WrongPassphraseException {
      // la clave cambió en otro dispositivo: hay que usar la clave de descifrado
      await store.forget(me.user.id);
      return false;
    }
    state = SessionState(SessionStatus.unlocked, me: me);
    unawaited(migratePq());
    return true;
  }

  /// Activa o desactiva el desbloqueo biométrico (pide la clave una vez para guardar la KEK).
  Future<void> setBiometric(bool on, {String? passphrase}) async {
    final me = state.me!;
    final store = ref.read(biometricStoreProvider);
    if (on) {
      if (!await store.authenticate('Confirma para activar el desbloqueo biométrico')) return;
      final kek = await _vault.unlockWithPassphrase(me, passphrase!);
      await store.save(me.user.id, kek);
    } else {
      await store.forget(me.user.id);
    }
    await ref.read(settingsProvider.notifier).setBiometricUnlock(on);
  }

  /// Recarga el perfil (p. ej. tras cambiar de hogar). Los datos del hogar se vuelven a pedir.
  Future<void> reloadMe() async {
    final current = state;
    if (current.status != SessionStatus.unlocked) return;
    final me = await _loadMe();
    _vault.reloadHouseholdKeys(me); // claves nuevas (acceso recién dado, rotación)
    state = SessionState(SessionStatus.unlocked, me: me);
  }

  Future<void> acceptInvitation(String id) async {
    await _api.post('/api/me/invitations/$id/accept', <String, dynamic>{});
    await reloadMe();
  }

  Future<void> acceptToken(String token) async {
    await _api.post('/api/invitations/accept', {'token': token});
    await reloadMe();
  }

  Future<void> setActiveHousehold(String householdId) async {
    await _api.put('/api/me/default-household', {'householdId': householdId});
    await reloadMe();
  }

  void lock() {
    if (state.status != SessionStatus.unlocked) return;
    _vault.lock();
    state = SessionState(SessionStatus.locked, me: state.me);
  }

  Future<void> logout() async {
    final me = state.me;
    _vault.lock();
    if (me != null) {
      await ref.read(biometricStoreProvider).forget(me.user.id);
      await ProfileStore().forget(me.user.id); // el perfil vive solo en este teléfono
      await AiStore().forget(me.user.id); // y las claves de IA
      await AiUsageStore().forget(me.user.id);
    }
    await ref.read(settingsProvider.notifier).setBiometricUnlock(false);
    await _api.logout();
    state = const SessionState(SessionStatus.signedOut);
  }
}

final sessionProvider = NotifierProvider<SessionNotifier, SessionState>(SessionNotifier.new);
