export type DocKind = 'QUOTE' | 'INVOICE';
export type DocStatus = 'DRAFT' | 'SENT' | 'ACCEPTED' | 'REJECTED' | 'PAID' | 'VOID';

/**
 * Ciclo de vida de un documento comercial. Un borrador se edita y se puede borrar; al emitirse (SENT)
 * recibe su número y ya no se edita ni se borra: se anula (VOID) y se hace otro.
 */
const TRANSITIONS: Record<DocKind, Record<DocStatus, DocStatus[]>> = {
  QUOTE: { DRAFT: ['SENT'], SENT: ['ACCEPTED', 'REJECTED', 'VOID'], ACCEPTED: ['SENT', 'VOID'], REJECTED: ['SENT', 'VOID'], PAID: [], VOID: [] },
  INVOICE: { DRAFT: ['SENT'], SENT: ['PAID', 'VOID'], PAID: ['SENT'], ACCEPTED: [], REJECTED: [], VOID: [] },
};

export const canTransition = (kind: DocKind, from: DocStatus, to: DocStatus) => TRANSITIONS[kind][from].includes(to);
