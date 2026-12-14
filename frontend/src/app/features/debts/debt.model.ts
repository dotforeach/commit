import type { Amortization } from './debt-math';

export type DebtKind = 'PERSONAL_LOAN' | 'MORTGAGE' | 'CAR_LOAN' | 'TAX' | 'CREDIT_CARD_BALANCE' | 'FAMILY_OR_FRIEND' | 'OTHER';
export type RateType = 'FIXED' | 'VARIABLE' | 'INDEXED' | 'NONE';
export type DebtStatus = 'ACTIVE' | 'PAID_OFF' | 'DEFAULTED' | 'CANCELLED';

export interface DebtPayload {
  name: string;
  lender: string | null;
  originalAmount: string;
  /** TNA como string decimal de fracción ("0.6" = 60%). */
  annualRate: string | null;
  indexName: string | null;
  minimumPayment: string | null;
  /** Crítica: si se deja de pagar se pierde un bien o hay sanciones. Ausente (deudas viejas): según el tipo. */
  critical?: boolean | null;
}

export interface PaymentPayload {
  amount: string;
  principalPart: string | null;
  interestPart: string | null;
  feesPart: string | null;
  // Desglose opcional de préstamos (FECI, seguros…). Ausente en pagos viejos.
  feciPart?: string | null;
  insurancePart?: string | null;
  deferredPart?: string | null;
  lateFeePart?: string | null;
}

export interface DebtPayment extends PaymentPayload {
  revision: string;
  id: string;
  transactionId: string | null;
  date: string;
}

export interface Debt extends DebtPayload {
  id: string;
  accountId: string | null;
  kind: DebtKind;
  currency: string;
  rateType: RateType;
  amortization: Amortization;
  termMonths: number | null;
  startDate: string;
  paymentDay: number | null;
  status: DebtStatus;
  revision: string;
  payments: DebtPayment[];
}

/** Tipos que por defecto se consideran críticos (se pierde la casa o el auto; recargos y embargos). */
export const CRITICAL_KINDS: readonly DebtKind[] = ['MORTGAGE', 'CAR_LOAN', 'TAX'];

export const isCritical = (d: Pick<Debt, 'kind' | 'critical'>): boolean => d.critical ?? CRITICAL_KINDS.includes(d.kind);

export type DebtDraft = Omit<Debt, 'id' | 'revision' | 'payments'>;

export interface DebtDto extends Omit<Debt, keyof DebtPayload | 'payments'> {
  payload: string;
  keyVersion: number;
  payments: { id: string; transactionId: string | null; date: string; payload: string; keyVersion: number; revision: string }[];
}

/** Lo que se puede corregir de un pago ya registrado. */
export type BreakdownDraft = Pick<PaymentPayload, 'principalPart' | 'interestPart' | 'feciPart' | 'insurancePart' | 'deferredPart' | 'lateFeePart'>;

export interface PaymentDraft extends BreakdownDraft {
  date: string;
  accountId: string;
  categoryId: string | null;
  amount: string;
  description: string;
}
