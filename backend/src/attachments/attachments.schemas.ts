import { z } from 'zod';
import { encryptedPayload } from '../common/encrypted.js';

/** Archivo de hasta 5 MB más lo que agrega el cifrado (versión, nonce y tag). */
export const MAX_ATTACHMENT_BYTES = 5 * 1024 * 1024 + 1 + 24 + 16;
export const MAX_PER_OWNER = 10;
export const HOUSEHOLD_QUOTA_BYTES = 200 * 1024 * 1024;

/** Campos de texto del formulario multipart que acompaña al archivo cifrado. */
export const createAttachmentSchema = z
  .object({
    id: z.uuid(),
    transactionId: z.uuid().optional(),
    debtId: z.uuid().optional(),
    payload: encryptedPayload,
    keyVersion: z.coerce.number().int().positive(),
  })
  .refine((a) => !a.transactionId !== !a.debtId, { message: 'El comprobante es de un movimiento o de una deuda' });
export type CreateAttachmentInput = z.infer<typeof createAttachmentSchema>;
