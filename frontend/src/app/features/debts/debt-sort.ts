export type DebtSort = 'balanceDesc' | 'balanceAsc' | 'rateDesc' | 'nextPayment';

export const DEBT_SORTS: readonly DebtSort[] = ['balanceDesc', 'balanceAsc', 'rateDesc', 'nextPayment'];

export interface SortableDebt {
  name: string;
  /** Saldo en una moneda común (la principal del hogar) para poder comparar. */
  balance: number;
  annualRate: number;
  paymentDay: number | null;
}

/** Días hasta el próximo día de pago (0 = hoy); sin día de pago, al final. */
const daysUntil = (day: number | null, today: number) => (day === null ? Infinity : (day - today + 31) % 31);

/** Ordena sin modificar la lista. Empates: por nombre, para que el orden sea estable. */
export function sortDebts<T extends SortableDebt>(debts: readonly T[], sort: DebtSort, todayDay: number): T[] {
  const by: Record<DebtSort, (a: T, b: T) => number> = {
    balanceDesc: (a, b) => b.balance - a.balance,
    balanceAsc: (a, b) => a.balance - b.balance,
    rateDesc: (a, b) => b.annualRate - a.annualRate,
    nextPayment: (a, b) => daysUntil(a.paymentDay, todayDay) - daysUntil(b.paymentDay, todayDay),
  };
  return [...debts].sort((a, b) => by[sort](a, b) || a.name.localeCompare(b.name, 'es'));
}

export const isDebtSort = (v: unknown): v is DebtSort => DEBT_SORTS.includes(v as DebtSort);
