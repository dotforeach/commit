import { v5 as uuidv5 } from 'uuid';

/**
 * Respaldo portable de Commit. El servidor entrega las filas del hogar CIFRADAS; el navegador
 * descifra el `payload` de cada una (`data`) para exportar, y al importar lo vuelve a cifrar con
 * la clave del hogar destino. Funciones puras: se prueban sin navegador ni red.
 */

/** Tablas en orden de dependencias, con su columna de identidad y columnas de personas. */
export const BACKUP_TABLES: { name: string; id: string; users?: string[] }[] = [
  { name: 'accounts', id: 'id', users: ['ownerUserId'] },
  { name: 'credit_cards', id: 'accountId' },
  { name: 'credit_card_statements', id: 'id' },
  { name: 'categories', id: 'id' },
  { name: 'assets', id: 'id' },
  { name: 'manual_asset_prices', id: 'id' },
  { name: 'household_exchange_rates', id: 'id' },
  { name: 'recurring_rules', id: 'id' },
  { name: 'transactions', id: 'id', users: ['createdById'] },
  { name: 'transaction_splits', id: 'id', users: ['userId'] },
  { name: 'budgets', id: 'id' },
  { name: 'budget_items', id: 'id' },
  { name: 'debts', id: 'id' },
  { name: 'debt_payments', id: 'id' },
  { name: 'installment_plans', id: 'id' },
  { name: 'card_installments', id: 'id' },
  { name: 'savings_goals', id: 'id' },
  { name: 'goal_contributions', id: 'id' },
  { name: 'investment_transactions', id: 'id' },
  { name: 'fixed_term_deposits', id: 'id' },
  { name: 'financial_health_scores', id: 'id' },
  { name: 'milestone_completions', id: 'id' },
  { name: 'net_worth_snapshots', id: 'id' },
  { name: 'reminders', id: 'id', users: ['createdById'] },
];
const TABLE = new Map(BACKUP_TABLES.map((t) => [t.name, t]));

export type RawRow = Record<string, unknown> & { payload: string; keyVersion: number };
export interface RawBackup {
  format: 'commit-backup-raw';
  version: 1;
  householdId: string;
  currentKeyVersion: number;
  exportedAt: string;
  tables: Record<string, RawRow[]>;
}

export type PortableRow = Record<string, unknown> & { data: unknown };
export interface PortableBackup {
  format: 'commit-backup';
  version: 1;
  app: string;
  exportedAt: string;
  sourceHouseholdId: string;
  baseCurrency: string;
  tables: Record<string, PortableRow[]>;
}

type Opener = (table: string, id: string, payload: string, keyVersion: number) => Promise<unknown>;
type Sealer = (table: string, id: string, data: unknown) => Promise<{ payload: string; keyVersion: number }>;

/** Exportar: cada `payload` cifrado pasa a `data` legible. */
export async function toPortable(raw: RawBackup, open: Opener, meta: { app: string; baseCurrency: string }): Promise<PortableBackup> {
  const tables: Record<string, PortableRow[]> = {};
  for (const { name, id } of BACKUP_TABLES) {
    tables[name] = await Promise.all(
      (raw.tables[name] ?? []).map(async ({ payload, keyVersion, ...plain }) => ({ ...plain, data: await open(name, plain[id] as string, payload, keyVersion) })),
    );
  }
  return { format: 'commit-backup', version: 1, app: meta.app, exportedAt: raw.exportedAt, sourceHouseholdId: raw.householdId, baseCurrency: meta.baseCurrency, tables };
}

export class InvalidBackupError extends Error {}

/** Lee un archivo y comprueba que sea un respaldo de Commit que esta versión entiende. */
export function parseBackup(text: string): PortableBackup {
  let json: unknown;
  try {
    json = JSON.parse(text);
  } catch {
    throw new InvalidBackupError('not-json');
  }
  const b = json as Partial<PortableBackup>;
  if (b?.format !== 'commit-backup') throw new InvalidBackupError('not-commit');
  if (b.version !== 1) throw new InvalidBackupError('version');
  if (typeof b.sourceHouseholdId !== 'string' || !b.tables || typeof b.tables !== 'object') throw new InvalidBackupError('not-commit');
  for (const [name, rows] of Object.entries(b.tables)) {
    if (!TABLE.has(name) || !Array.isArray(rows)) throw new InvalidBackupError('not-commit');
    const idCol = TABLE.get(name)!.id;
    for (const r of rows) if (!r || typeof r !== 'object' || typeof (r as Record<string, unknown>)[idCol] !== 'string' || !('data' in r)) throw new InvalidBackupError('not-commit');
  }
  return b as PortableBackup;
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const day = (iso: unknown) => String(iso ?? '').slice(0, 10);

/**
 * Prepara la importación al hogar `targetHouseholdId`, que ya tiene `existing` (su respaldo crudo).
 *
 * - Mismo hogar: se conservan los IDs (lo que ya existe se omite en el servidor).
 * - Otro hogar: los IDs originales pueden seguir en uso (en el hogar de origen), así que cada uno
 *   pasa a un UUID v5 derivado del original y del hogar destino. Es determinista: importar dos
 *   veces el mismo respaldo da los mismos IDs y no duplica nada.
 * - Lo que el hogar destino ya tiene por clave natural se reutiliza en vez de duplicarlo:
 *   categorías del sistema (por `systemKey`), presupuestos (por año y mes) y resúmenes de tarjeta
 *   (por tarjeta y fecha de cierre). Sus referencias se reescriben al ID existente.
 * - Las columnas de personas no se tocan (el servidor las ajusta si no son miembros).
 */
export function planImport(backup: PortableBackup, existing: RawBackup, targetHouseholdId: string): { tables: Record<string, PortableRow[]>; merged: number } {
  const same = backup.sourceHouseholdId === targetHouseholdId;
  const exported = new Set<string>();
  for (const { name, id } of BACKUP_TABLES) for (const r of backup.tables[name] ?? []) exported.add(r[id] as string);
  const base = (id: string) => (same ? id : uuidv5(id, targetHouseholdId));

  // Reutilizar lo que el destino ya tiene por clave natural
  const reuse = new Map<string, string>();
  const bySystemKey = new Map((existing.tables['categories'] ?? []).filter((c) => c['systemKey']).map((c) => [c['systemKey'] as string, c['id'] as string]));
  for (const c of backup.tables['categories'] ?? []) {
    const hit = c['systemKey'] ? bySystemKey.get(c['systemKey'] as string) : undefined;
    if (hit) reuse.set(c['id'] as string, hit);
  }
  const byMonth = new Map((existing.tables['budgets'] ?? []).map((b) => [`${b['year']}-${b['month']}`, b['id'] as string]));
  for (const b of backup.tables['budgets'] ?? []) {
    const hit = byMonth.get(`${b['year']}-${b['month']}`);
    if (hit) reuse.set(b['id'] as string, hit);
  }
  const mapId = (v: string) => reuse.get(v) ?? (exported.has(v) ? base(v) : v);
  const byStatement = new Map((existing.tables['credit_card_statements'] ?? []).map((s) => [`${s['creditCardId']}|${day(s['closingDate'])}`, s['id'] as string]));
  for (const s of backup.tables['credit_card_statements'] ?? []) {
    const hit = byStatement.get(`${mapId(s['creditCardId'] as string)}|${day(s['closingDate'])}`);
    if (hit) reuse.set(s['id'] as string, hit);
  }

  const tables: Record<string, PortableRow[]> = {};
  let merged = 0;
  for (const { name, id, users = [] } of BACKUP_TABLES) {
    tables[name] = [];
    for (const row of backup.tables[name] ?? []) {
      if (reuse.has(row[id] as string) && ['categories', 'budgets', 'credit_card_statements'].includes(name)) {
        merged++;
        continue; // el destino ya lo tiene: no se inserta, solo se reescriben las referencias
      }
      const out: PortableRow = { data: row.data };
      for (const [col, v] of Object.entries(row)) {
        if (col === 'data') continue;
        out[col] = typeof v === 'string' && UUID.test(v) && !users.includes(col) ? mapId(v) : v;
      }
      tables[name].push(out);
    }
  }
  return { tables, merged };
}

/** Cifra cada fila con la clave del hogar destino (el ID de la fila va como dato asociado). */
export async function sealRows(table: string, rows: PortableRow[], seal: Sealer): Promise<RawRow[]> {
  const idCol = TABLE.get(table)!.id;
  return Promise.all(rows.map(async ({ data, ...plain }) => ({ ...plain, ...(await seal(table, plain[idCol] as string, data)) })));
}

/** Cantidad de filas por tabla (para el resumen antes de importar). */
export function countRows(b: PortableBackup): { table: string; count: number }[] {
  return BACKUP_TABLES.map(({ name }) => ({ table: name, count: b.tables[name]?.length ?? 0 })).filter((x) => x.count > 0);
}
