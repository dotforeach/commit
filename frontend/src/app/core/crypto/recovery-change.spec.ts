import type { MeResponse } from '../api/api.types';
import { generateIdentity, sealPrivateKeys } from './identity';
import { keyUpdateSignedMessage } from './key-update';
import { KeyVaultService, WrongRecoveryPhraseError } from './key-vault.service';
import { generateRecoveryPhrase, pickCheckPositions, recoveryKeyFromPhrase } from './recovery-phrase';
import { RECOVERY_SHEET_FILENAME, recoverySheetPdf } from './recovery-sheet';
import { fromBase64, getSodium, toBase64 } from './sodium';

describe('nueva frase de recuperación', () => {
  it('cifra las claves con la frase nueva, firma solo la parte de recuperación y la anterior deja de servir', async () => {
    const s = await getSodium();
    const identity = await generateIdentity();
    const oldPhrase = generateRecoveryPhrase();
    const oldSalt = s.randombytes_buf(16);
    const oldSealed = await sealPrivateKeys(identity, await recoveryKeyFromPhrase(oldPhrase, oldSalt), 'recovery');
    const me = {
      user: { id: '0190f3a4-0000-7000-8000-000000000001' },
      keys: {
        keyVersion: 3,
        publicKey: await toBase64(identity.boxPublicKey),
        signingPublicKey: await toBase64(identity.signPublicKey),
        encryptedPrivateKeys: await toBase64(s.randombytes_buf(80)),
        recoveryEncryptedKeys: await toBase64(oldSealed),
        recoveryKdfSalt: await toBase64(oldSalt),
      },
    } as unknown as MeResponse;

    const vault = new KeyVaultService();
    const newPhrase = generateRecoveryPhrase();
    const req = await vault.buildRecoveryChange(me, identity, newPhrase);
    expect(req.keyVersion).toBe(3);
    expect(req.passphrase).toBeUndefined();

    // La firma cubre solo los campos de recuperación (igual que verifica el backend)
    const recoveryEncryptedKeys = await fromBase64(req.recovery!.recoveryEncryptedKeys);
    const recoveryKdfSalt = await fromBase64(req.recovery!.recoveryKdfSalt);
    const message = await keyUpdateSignedMessage(me.user.id, 3, { recoveryEncryptedKeys, recoveryKdfSalt });
    expect(s.crypto_sign_verify_detached(await fromBase64(req.signature), message, identity.signPublicKey)).toBe(true);

    const updated = { ...me, keys: { ...me.keys, ...req.recovery } } as MeResponse;
    const opened = await vault.openWithRecoveryPhrase(updated, newPhrase);
    expect(opened.signSecretKey).toEqual(identity.signSecretKey);
    await expect(vault.openWithRecoveryPhrase(updated, oldPhrase)).rejects.toBeInstanceOf(WrongRecoveryPhraseError);
  });

  it('elige 3 posiciones distintas, ordenadas y dentro de la frase', () => {
    for (let i = 0; i < 50; i++) {
      const p = pickCheckPositions();
      expect(p).toHaveLength(3);
      expect(new Set(p).size).toBe(3);
      expect([...p].sort((a, b) => a - b)).toEqual(p);
      expect(p.every((n) => n >= 0 && n < 24)).toBe(true);
    }
  });

  it('arma la hoja para imprimir como PDF con las 24 palabras', async () => {
    const words = Array.from({ length: 24 }, (_, i) => `palabra${i + 1}`);
    const blob = await recoverySheetPdf(words, { displayName: 'Ana', email: 'ana@example.com' }, {
      title: 'Commit · Hoja de recuperación',
      subtitle: 'Estas 24 palabras abren tus datos.',
      account: 'Cuenta',
      generated: 'Generada el',
      howTitle: 'Cómo cuidarla',
      how: ['Guárdala impresa.', 'No la compartas.'],
      footer: 'Generada en tu dispositivo.',
    }, new Date(2026, 11, 3));
    expect(RECOVERY_SHEET_FILENAME).toMatch(/\.pdf$/);
    const text = await blob.text();
    expect(text.startsWith('%PDF-')).toBe(true);
    for (const w of words) expect(text).toContain(`(${w})`);
    expect(text).toContain('ana@example.com');
    expect(text).toContain('03/12/2026');
  });
});
