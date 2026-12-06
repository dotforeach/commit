import type { MeResponse } from '../api/api.types';
import { generateIdentity, sealPrivateKeys } from './identity';
import { deriveKeyFromPassphrase, randomSalt, type KdfParams } from './kdf';
import { KeyVaultService, WrongRecoveryPhraseError, type UpdateKeysRequest } from './key-vault.service';
import { generateHouseholdKey, wrapHouseholdKey } from './member-key';
import { householdsToCheck, readyToRotate } from './pq-migration.service';
import { generateRecoveryPhrase, recoveryKeyFromPhrase } from './recovery-phrase';
import { toBase64 } from './sodium';

// Parámetros mínimos para que el test sea rápido (producción: 128 MiB).
const FAST_KDF = { alg: 'argon2id13', opsLimit: 1, memLimit: 8 * 1024 * 1024 } as KdfParams & { alg: 'argon2id13' };
const PASSPHRASE = 'clave de descifrado vieja';

/** Una cuenta creada antes del cifrado poscuántico: solo X25519, con su hogar envuelto en sealed box. */
async function legacyAccount() {
  const identity = await generateIdentity();
  const phrase = generateRecoveryPhrase();
  const kdfSalt = await randomSalt();
  const recoveryKdfSalt = await randomSalt();
  const kek = await deriveKeyFromPassphrase(PASSPHRASE, kdfSalt, FAST_KDF);
  const rk = await recoveryKeyFromPhrase(phrase, recoveryKdfSalt);
  const householdKey = await generateHouseholdKey();
  const w = await wrapHouseholdKey({ householdKey, householdId: 'h1', version: 1, recipientUserId: 'u1', recipientPublicKey: identity.boxPublicKey, signer: identity });
  const me: MeResponse = {
    user: { id: 'u1', email: 'a@b.c', displayName: 'A', username: null, discoverable: false, locale: 'es-PA', timezone: 'America/Panama', defaultHouseholdId: 'h1', onboardingStep: 0, onboardingCompletedAt: null, emailVerifiedAt: null },
    keys: {
      keyVersion: 1,
      publicKey: await toBase64(identity.boxPublicKey),
      signingPublicKey: await toBase64(identity.signPublicKey),
      encryptedPrivateKeys: await toBase64(await sealPrivateKeys(identity, kek, 'passphrase')),
      kdfSalt: await toBase64(kdfSalt),
      kdfParams: FAST_KDF,
      recoveryEncryptedKeys: await toBase64(await sealPrivateKeys(identity, rk, 'recovery')),
      recoveryKdfSalt: await toBase64(recoveryKdfSalt),
      pqPublicKey: null,
      pqPublicKeySignature: null,
      pqEncryptedSeed: null,
      pqRecoveryEncryptedSeed: null,
    },
    households: [
      {
        id: 'h1', baseCurrency: 'USD', isPersonal: true, currentKeyVersion: 1, currentKeyPqOnly: false, usdRateType: 'OFFICIAL', payload: '', keyVersion: 1, role: 'OWNER', status: 'ACTIVE',
        memberKeys: [{ version: 1, userKeyVersion: 1, wrappedKey: await toBase64(w.wrappedKey), signature: await toBase64(w.signature), wrappedKeyPq: null, signaturePq: null, wrappedById: 'u1', wrappedBySigningPublicKey: null }],
      },
    ],
  };
  return { me, phrase, householdKey };
}

/** Lo que haría el servidor con PUT /me/keys (sin verificar firmas: eso lo prueba el backend). */
function applyKeys(me: MeResponse, r: UpdateKeysRequest): MeResponse {
  const keys = { ...me.keys, ...r.passphrase, ...r.recovery };
  for (const k of ['pqPublicKey', 'pqPublicKeySignature', 'pqEncryptedSeed', 'pqRecoveryEncryptedSeed'] as const) if (r[k]) keys[k] = r[k]!;
  return { ...me, keys };
}

describe('migración poscuántica de una cuenta existente', () => {
  it('desbloquear → publicar X-Wing → envolver mis claves → sellar con la frase → solo poscuántico', async () => {
    const { me, phrase, householdKey } = await legacyAccount();
    const vault = new KeyVaultService();

    // 1) Al desbloquear con la clave de descifrado queda armado el alta de la clave X-Wing
    await vault.unlockWithPassphrase(me, PASSPHRASE);
    const enrollment = vault.takePendingEnrollment()!;
    expect(enrollment.pqPublicKey).toBeTruthy();
    expect(enrollment.pqEncryptedSeed).toBeTruthy();
    expect(enrollment.passphrase).toBeUndefined(); // no toca las claves privadas cifradas
    expect(vault.takePendingEnrollment()).toBeNull(); // una sola vez
    let server = applyKeys(me, enrollment);

    // 2) Con la frase todavía sin sellar, mis claves de hogar van en los dos formatos
    const [item] = await vault.ownRewraps(server);
    expect(item.wrappedKey && item.wrappedKeyPq).toBeTruthy();
    server.households[0].memberKeys[0] = { ...server.households[0].memberKeys[0], ...item, wrappedById: 'u1' } as never;

    // Otro desbloqueo (nueva pestaña): abre la semilla con la clave de descifrado y la clave del hogar por X-Wing
    const again = new KeyVaultService();
    await again.unlockWithPassphrase(server, PASSPHRASE);
    expect(again.takePendingEnrollment()).toBeNull();
    expect(again.householdKey('h1', 1)).toEqual(householdKey);

    // 3) Una frase equivocada no sella nada; la correcta sí
    await expect(again.buildPqRecoverySeal(server, generateRecoveryPhrase())).rejects.toBeInstanceOf(WrongRecoveryPhraseError);
    server = applyKeys(server, await again.buildPqRecoverySeal(server, phrase));
    expect(server.keys.pqRecoveryEncryptedSeed).toBeTruthy();

    // El servidor borra el envoltorio clásico: se sigue abriendo solo con el poscuántico…
    server.households[0].memberKeys[0] = { ...server.households[0].memberKeys[0], wrappedKey: null, signature: null };
    const third = new KeyVaultService();
    await third.unlockWithPassphrase(server, PASSPHRASE);
    expect(third.householdKey('h1', 1)).toEqual(householdKey);
    expect(await third.ownRewraps(server)).toEqual([]);

    // …y también recuperando con la frase (la semilla está sellada con ella)
    const recovered = await new KeyVaultService().openWithRecoveryPhrase(server, phrase);
    expect(recovered.pq).toBeDefined();
    const fourth = new KeyVaultService();
    await fourth.unlockWithIdentity(server, recovered);
    expect(fourth.householdKey('h1', 1)).toEqual(householdKey);
  });

  it('cambiar la clave de descifrado vuelve a sellar la semilla (no se pierde la clave X-Wing)', async () => {
    const { me } = await legacyAccount();
    const vault = new KeyVaultService();
    await vault.unlockWithPassphrase(me, PASSPHRASE);
    const server = applyKeys(me, vault.takePendingEnrollment()!);
    const identity = await vault.openWithPassphrase(server, PASSPHRASE);
    const change = await vault.buildPassphraseChange(server, identity, 'clave nueva de descifrado');
    expect(change.pqEncryptedSeed).toBeTruthy();
    expect(change.pqPublicKey).toBeUndefined(); // la misma clave, no una nueva
    const after = applyKeys(server, change);
    // buildPassphraseChange usa los parámetros por defecto (lentos): solo verificamos que la semilla se reselló
    expect(after.keys.pqEncryptedSeed).not.toBe(server.keys.pqEncryptedSeed);
  });
});

describe('rotación poscuántica automática', () => {
  it('solo cuando TODOS los miembros activos completaron (los pendientes de acceso no cuentan)', () => {
    expect(readyToRotate([{ status: 'ACTIVE', pqComplete: true }, { status: 'PENDING_KEY', pqComplete: false }])).toBe(true);
    expect(readyToRotate([{ status: 'ACTIVE', pqComplete: true }, { status: 'ACTIVE', pqComplete: false }])).toBe(false);
    expect(readyToRotate([])).toBe(false);
  });

  it('solo en hogares que administro y cuya clave actual no es ya solo poscuántica', async () => {
    const { me } = await legacyAccount();
    const h = me.households[0];
    const mk = (over: Partial<typeof h>) => ({ ...h, ...over });
    const households = [
      mk({ id: 'a', role: 'OWNER' }),
      mk({ id: 'b', role: 'ADMIN', currentKeyPqOnly: true }),
      mk({ id: 'c', role: 'MEMBER' }),
      mk({ id: 'd', role: 'ADMIN', status: 'PENDING_KEY' }),
    ];
    expect(householdsToCheck({ ...me, households }).map((x) => x.id)).toEqual(['a']);
  });
});
