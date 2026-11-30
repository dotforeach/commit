import { addDecimals, parseDecimalInput } from '../../core/money/decimal';
import { salaryBreakdown, type SalaryBreakdown } from '../tools/tax-math';
import type { RecurringRule } from './recurring.model';

/** Cuándo se cobra el sueldo: una vez al mes o en dos quincenas. */
export type PaySchedule = { kind: 'monthly'; day: number } | { kind: 'biweekly'; days: [number, number] };

/** Quincenas habituales en Panamá; también se pueden elegir los dos días. */
export const BIWEEKLY_PRESETS = [
  { key: '15-30', days: [15, 30] as [number, number] },
  { key: '10-25', days: [10, 25] as [number, number] },
] as const;
export type BiweeklyPreset = (typeof BIWEEKLY_PRESETS)[number]['key'] | 'custom';

export interface SalaryPart {
  dayOfMonth: number;
  /** Monto neto de este cobro (decimal canónico). */
  amount: string;
  part: 'single' | 'first' | 'second';
}

const validDay = (d: number) => Number.isInteger(d) && d >= 1 && d <= 31;

export function isValidSchedule(s: PaySchedule): boolean {
  if (s.kind === 'monthly') return validDay(s.day);
  return validDay(s.days[0]) && validDay(s.days[1]) && s.days[0] !== s.days[1];
}

/** Monto en centavos (los montos del sueldo nunca son negativos). */
const toCents = (amount: string) => {
  const [int, frac = ''] = amount.split('.');
  return Number(int) * 100 + Number(frac.padEnd(2, '0').slice(0, 2));
};
/** Centavos → decimal canónico de la app (sin ceros sobrantes: "1200", "433.5"). */
const fromCents = (cents: number) => addDecimals(`${Math.floor(cents / 100)}.${String(cents % 100).padStart(2, '0')}`);

/**
 * Reparte el sueldo neto mensual en los cobros del mes. En quincenas, la primera lleva la mitad
 * redondeada hacia abajo y la segunda el resto: la suma da siempre el sueldo exacto.
 */
export function splitSalary(monthlyNet: string, schedule: PaySchedule): SalaryPart[] {
  if (schedule.kind === 'monthly') return [{ dayOfMonth: schedule.day, amount: fromCents(toCents(monthlyNet)), part: 'single' }];
  const total = toCents(monthlyNet);
  const first = Math.floor(total / 2);
  const [a, b] = [...schedule.days].sort((x, y) => x - y);
  return [
    { dayOfMonth: a, amount: fromCents(first), part: 'first' },
    { dayOfMonth: b, amount: fromCents(total - first), part: 'second' },
  ];
}

/** Descuentos de ley sobre el bruto mensual (la misma cuenta que la calculadora de impuestos). */
export function netFromGross(grossMonthly: string): SalaryBreakdown {
  return salaryBreakdown(Number(grossMonthly));
}

/** El neto mensual a registrar: el escrito, o el calculado desde el bruto. */
export function monthlyNet(amountInput: string, isGross: boolean): string | null {
  const amount = parseDecimalInput(amountInput);
  if (!amount || Number(amount) <= 0) return null;
  if (!isGross) return amount;
  const net = netFromGross(amount).net;
  return net > 0 ? addDecimals(net.toFixed(2)) : null;
}

/** Lee el sueldo ya configurado (reglas activas "Es mi sueldo" mensuales) para editarlo. */
export function currentSalary(rules: RecurringRule[]): { monthlyNet: string; schedule: PaySchedule; accountId: string; rules: RecurringRule[] } | null {
  const salary = rules.filter((r) => r.isSalary && r.active && r.type === 'INCOME' && r.frequency === 'MONTHLY' && r.dayOfMonth !== null);
  if (salary.length === 0) return null;
  const monthly = addDecimals(...salary.map((r) => r.amount));
  const days = salary.map((r) => r.dayOfMonth!).sort((a, b) => a - b);
  const schedule: PaySchedule = salary.length === 2 ? { kind: 'biweekly', days: [days[0], days[1]] } : { kind: 'monthly', day: days[0] };
  return { monthlyNet: monthly, schedule, accountId: salary[0].accountId, rules: salary };
}

/** Qué preset corresponde a unos días de quincena. */
export function presetOf(days: [number, number]): BiweeklyPreset {
  const [a, b] = [...days].sort((x, y) => x - y);
  return BIWEEKLY_PRESETS.find((p) => p.days[0] === a && p.days[1] === b)?.key ?? 'custom';
}
