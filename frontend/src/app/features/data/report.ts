import { type PieSlice, toSlices } from '../../shared/pie';
import type { PortableBackup } from './backup-codec';

/** Tipos de movimiento que restan / suman (las transferencias no son gasto ni ingreso). */
const EXPENSE = new Set(['EXPENSE']);
const INCOME = new Set(['INCOME']);

export interface ReportRow {
  date: string;
  type: string;
  account: string;
  category: string;
  description: string;
  amount: number;
  currency: string;
}

export interface Report {
  household: string;
  baseCurrency: string;
  exportedAt: string;
  from: string | null;
  to: string | null;
  accounts: { name: string; type: string; currency: string }[];
  rows: ReportRow[];
  income: number;
  expense: number;
  byCategory: PieSlice[];
  counts: { table: string; count: number }[];
}

type Data = Record<string, unknown>;
const str = (v: unknown) => (typeof v === 'string' ? v : '');
const num = (v: unknown) => Number(v) || 0;

/** Arma el resumen legible (PDF, hoja "Resumen") a partir del respaldo descifrado. */
export function buildReport(b: PortableBackup, labels: { uncategorized: string; other: string }): Report {
  const accounts = new Map((b.tables['accounts'] ?? []).map((a) => [a['id'] as string, { name: str((a.data as Data)?.['name']), type: str(a['type']), currency: str(a['currency']) }]));
  const categories = new Map((b.tables['categories'] ?? []).map((c) => [c['id'] as string, str((c.data as Data)?.['name'])]));
  const rows: ReportRow[] = (b.tables['transactions'] ?? [])
    .map((t) => {
      const d = (t.data ?? {}) as Data;
      const acc = accounts.get(t['accountId'] as string);
      return {
        date: str(t['date']).slice(0, 10),
        type: str(t['type']),
        account: acc?.name ?? '',
        category: categories.get(t['categoryId'] as string) ?? '',
        description: str(d['description']),
        amount: num(d['amount']),
        currency: acc?.currency ?? b.baseCurrency,
      };
    })
    .sort((x, y) => (x.date < y.date ? 1 : x.date > y.date ? -1 : 0));
  const inBase = rows.filter((r) => r.currency === b.baseCurrency);
  const spend = new Map<string, number>();
  for (const r of inBase) if (EXPENSE.has(r.type)) spend.set(r.category || labels.uncategorized, (spend.get(r.category || labels.uncategorized) ?? 0) + r.amount);
  const dates = rows.map((r) => r.date).filter(Boolean).sort();
  return {
    household: b.sourceHouseholdId,
    baseCurrency: b.baseCurrency,
    exportedAt: b.exportedAt,
    from: dates[0] ?? null,
    to: dates.at(-1) ?? null,
    accounts: [...accounts.values()],
    rows,
    income: inBase.filter((r) => INCOME.has(r.type)).reduce((s, r) => s + r.amount, 0),
    expense: inBase.filter((r) => EXPENSE.has(r.type)).reduce((s, r) => s + r.amount, 0),
    byCategory: toSlices([...spend].map(([label, value]) => ({ label, value })), labels.other),
    counts: Object.entries(b.tables).map(([table, list]) => ({ table, count: list.length })).filter((c) => c.count > 0),
  };
}
