import { z } from 'zod';
import { base64Bytes } from '../common/base64.js';
import { keyVersion } from '../common/encrypted.js';

/** Una respuesta puede ser larga (hasta ~16 000 tokens), más que un registro normal. */
const payload = base64Bytes({ min: 1 + 24 + 16, max: 128 * 1024 });

/** Topes para que el historial no crezca sin fin. */
export const MAX_CONVERSATIONS = 500;
export const MAX_MESSAGES = 1000;

export const createConversationSchema = z.object({ id: z.uuid(), payload, keyVersion });
export type CreateConversationInput = z.infer<typeof createConversationSchema>;

export const appendMessagesSchema = z.object({ items: z.array(z.object({ id: z.uuid(), payload, keyVersion })).min(1).max(4) });
export type AppendMessagesInput = z.infer<typeof appendMessagesSchema>;

/** Solo cambia el contenido (p. ej. una propuesta pasó a guardada). */
export const updateMessageSchema = z.object({ payload, keyVersion });
export type UpdateMessageInput = z.infer<typeof updateMessageSchema>;
