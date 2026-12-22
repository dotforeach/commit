import { describe, expect, it } from 'vitest';
import { canTransition } from './business.rules.js';

describe('ciclo de vida de documentos', () => {
  it('un borrador solo se emite', () => {
    expect(canTransition('INVOICE', 'DRAFT', 'SENT')).toBe(true);
    expect(canTransition('INVOICE', 'DRAFT', 'PAID')).toBe(false);
    expect(canTransition('QUOTE', 'DRAFT', 'ACCEPTED')).toBe(false);
  });
  it('la cotización se acepta o rechaza; la factura se paga', () => {
    expect(canTransition('QUOTE', 'SENT', 'ACCEPTED')).toBe(true);
    expect(canTransition('INVOICE', 'SENT', 'ACCEPTED')).toBe(false);
    expect(canTransition('INVOICE', 'SENT', 'PAID')).toBe(true);
    expect(canTransition('QUOTE', 'SENT', 'PAID')).toBe(false);
  });
  it('lo anulado no vuelve', () => {
    for (const to of ['SENT', 'PAID', 'ACCEPTED', 'DRAFT'] as const) expect(canTransition('INVOICE', 'VOID', to)).toBe(false);
    expect(canTransition('INVOICE', 'SENT', 'VOID')).toBe(true);
  });
});
