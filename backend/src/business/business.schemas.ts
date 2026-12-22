import { z } from 'zod';
import { base64Bytes } from '../common/base64.js';
import { isoDate, revision } from '../common/sync.js';

const encryptedPayload = base64Bytes({ min: 1 + 24 + 16, max: 64 * 1024 });

export const clientFields = { payload: encryptedPayload, keyVersion: z.int().positive() };
/** `isIssuer`: el perfil del propio negocio (uno por hogar). */
export const createClientSchema = z.object({ id: z.uuid(), isIssuer: z.boolean().default(false), ...clientFields });
export type CreateClientInput = z.infer<typeof createClientSchema>;
export const updateClientSchema = z.object({ expectedRevision: revision, ...clientFields });
export type UpdateClientInput = z.infer<typeof updateClientSchema>;

const docFields = {
  clientId: z.uuid().nullable(),
  issueDate: isoDate,
  dueDate: isoDate.nullable(),
  currency: z.string().trim().toUpperCase().min(3).max(10),
  payload: encryptedPayload,
  keyVersion: z.int().positive(),
};
/** Siempre nace como borrador. */
export const createDocumentSchema = z.object({ id: z.uuid(), kind: z.enum(['QUOTE', 'INVOICE']), ...docFields });
export type CreateDocumentInput = z.infer<typeof createDocumentSchema>;
/** Solo se edita un borrador. */
export const updateDocumentSchema = z.object({ expectedRevision: revision, ...docFields });
export type UpdateDocumentInput = z.infer<typeof updateDocumentSchema>;

/** Cambio de estado; el payload es opcional (p. ej. para anotar la fecha de pago o el movimiento creado). */
export const documentStatusSchema = z.object({
  expectedRevision: revision,
  status: z.enum(['SENT', 'ACCEPTED', 'REJECTED', 'PAID', 'VOID']),
  payload: encryptedPayload.optional(),
  keyVersion: z.int().positive().optional(),
});
export type DocumentStatusInput = z.infer<typeof documentStatusSchema>;
