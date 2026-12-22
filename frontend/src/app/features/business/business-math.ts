import { parseDecimalInput } from '../../core/money/decimal';
import type { DocItem } from './business.model';

/** Aritmética exacta con BigInt: cantidades y precios a 4 decimales; resultados en centavos, redondeo a la mitad hacia arriba. */
const S = 10_000n;

function units(input: string): bigint {
  const v = parseDecimalInput(input);
  if (v === null) return 0n;
  const negative = v.startsWith('-');
  const [int, frac = ''] = v.replace('-', '').split('.');
  const u = BigInt(int || '0') * S + BigInt((frac + '0000').slice(0, 4));
  return negative ? -u : u;
}

function roundDiv(n: bigint, d: bigint): bigint {
  const negative = n < 0n;
  const abs = negative ? -n : n;
  const q = (abs * 2n + d) / (d * 2n);
  return negative ? -q : q;
}

export const centsToString = (cents: bigint): string => {
  const negative = cents < 0n;
  const abs = negative ? -cents : cents;
  return `${negative ? '-' : ''}${abs / 100n}.${(abs % 100n).toString().padStart(2, '0')}`;
};

export interface LineTotals {
  gross: bigint;
  discount: bigint;
  net: bigint;
  tax: bigint;
  total: bigint;
}

/** Importes de una línea: cantidad × precio, menos descuento, más impuesto sobre lo que queda. */
export function lineTotals(item: DocItem): LineTotals {
  const gross = roundDiv(units(item.quantity) * units(item.unitPrice), S * 100n);
  const discount = roundDiv(gross * units(item.discountPct), 100n * S);
  const net = gross - discount;
  const tax = roundDiv(net * units(item.taxPct), 100n * S);
  return { gross, discount, net, tax, total: net + tax };
}

export interface DocTotals {
  subtotal: string;
  discount: string;
  tax: string;
  total: string;
}

export function documentTotals(items: DocItem[]): DocTotals {
  let gross = 0n;
  let discount = 0n;
  let tax = 0n;
  for (const l of items.map(lineTotals)) {
    gross += l.gross;
    discount += l.discount;
    tax += l.tax;
  }
  return { subtotal: centsToString(gross), discount: centsToString(discount), tax: centsToString(tax), total: centsToString(gross - discount + tax) };
}

/** Desglose de impuestos por tasa ("7" → monto), para mostrar en el documento. */
export function taxByRate(items: DocItem[]): { rate: string; amount: string }[] {
  const map = new Map<string, bigint>();
  for (const item of items) {
    const rate = parseDecimalInput(item.taxPct) ?? '0';
    const t = lineTotals(item).tax;
    if (t !== 0n) map.set(rate, (map.get(rate) ?? 0n) + t);
  }
  return [...map].sort((a, b) => Number(a[0]) - Number(b[0])).map(([rate, cents]) => ({ rate, amount: centsToString(cents) }));
}

/** Una línea con descripción y precio válidos (las vacías se ignoran). */
export const isFilledItem = (i: DocItem) => i.description.trim() !== '' && parseDecimalInput(i.unitPrice) !== null && parseDecimalInput(i.quantity) !== null;
