import { z } from 'zod';
import { kdfParamsSchema } from '../auth/auth.schemas.js';
import { base64Bytes } from '../common/base64.js';
import { PQ_PUBLIC_KEY_BYTES, pqSealedSeed, wrapFields, wrapRefine, wrapRefineMessage } from '../households/member-key-wraps.js';

/**
 * Reemplazo de las claves privadas cifradas (cambio de clave de descifrado y/o nueva frase) y
 * migración poscuántica: publicar la clave X-Wing (firmada) y su semilla sellada con la clave de
 * descifrado y/o con la frase.
 */
export const updateKeysSchema = z
  .object({
    keyVersion: z.int().positive(),
    passphrase: z
      .object({
        encryptedPrivateKeys: base64Bytes({ min: 40, max: 1024 }),
        kdfSalt: base64Bytes({ exact: 16 }),
        kdfParams: kdfParamsSchema,
      })
      .optional(),
    recovery: z
      .object({
        recoveryEncryptedKeys: base64Bytes({ min: 40, max: 1024 }),
        recoveryKdfSalt: base64Bytes({ exact: 16 }),
      })
      .optional(),
    pqPublicKey: base64Bytes({ exact: PQ_PUBLIC_KEY_BYTES }).optional(),
    pqPublicKeySignature: base64Bytes({ exact: 64 }).optional(),
    pqEncryptedSeed: pqSealedSeed.optional(),
    pqRecoveryEncryptedSeed: pqSealedSeed.optional(),
    signature: base64Bytes({ exact: 64 }),
  })
  .refine((v) => v.passphrase || v.recovery || v.pqPublicKey || v.pqEncryptedSeed || v.pqRecoveryEncryptedSeed, { message: 'Nada para actualizar' })
  .refine((v) => !!v.pqPublicKey === !!v.pqPublicKeySignature, { message: 'La clave poscuántica va con su firma' });
export type UpdateKeysInput = z.infer<typeof updateKeysSchema>;

/** La persona vuelve a envolver, para sí misma, las claves de hogar que ya tiene (migración). */
export const rewrapOwnSchema = z.object({
  items: z
    .array(z.object({ householdId: z.uuid(), version: z.int().positive(), ...wrapFields }).refine(wrapRefine, wrapRefineMessage))
    .min(1)
    .max(500),
});
export type RewrapOwnInput = z.infer<typeof rewrapOwnSchema>;
