import { addDecimals, compareDecimals, subDecimals, ZERO } from '../../core/money/decimal';
import type { DebtKind, PaymentPayload } from './debt.model';

/** Conceptos de un pago que no bajan la deuda. Todos opcionales: lo que sobra es capital. */
export const CHARGE_FIELDS = ['interestPart', 'feciPart', 'insurancePart', 'deferredPart', 'lateFeePart'] as const;
export type ChargeField = (typeof CHARGE_FIELDS)[number];
export type Charges = Partial<Record<ChargeField, string | null>>;

/** Los préstamos ofrecen el desglose completo (FECI, seguros…); el resto, solo el interés. */
export const LOAN_KINDS: readonly DebtKind[] = ['PERSONAL_LOAN', 'MORTGAGE', 'CAR_LOAN'];

export function principalOf(amount: string, charges: Charges): string {
  return subDecimals(amount, addDecimals(...CHARGE_FIELDS.map((f) => charges[f] ?? ZERO), ZERO));
}

export type BreakdownConcept = 'principalPart' | ChargeField | 'feesPart';
const CONCEPTS: readonly BreakdownConcept[] = ['principalPart', ...CHARGE_FIELDS, 'feesPart'];

/** En qué se fue lo pagado (uno o varios pagos), sin los conceptos en cero. */
export function breakdownOf(payments: readonly PaymentPayload[]): { concept: BreakdownConcept; amount: string }[] {
  // Un pago sin desglose (p. ej. desde un comprobante) es todo capital, igual que en el saldo.
  const value = (p: PaymentPayload, c: BreakdownConcept) => (c === 'principalPart' ? (p.principalPart ?? p.amount) : (p[c] ?? ZERO));
  return CONCEPTS.map((concept) => ({ concept, amount: addDecimals(...payments.map((p) => value(p, concept)), ZERO) })).filter(
    (row) => compareDecimals(row.amount, ZERO) !== 0,
  );
}
