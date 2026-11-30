import { BadRequestException, Injectable } from '@nestjs/common';
import { z } from 'zod';
import { HouseholdAccessService } from '../households/household-access.service.js';
import { PrismaService } from '../prisma/prisma.service.js';
import { BACKUP_TABLES, type BackupTable, type ColType } from './backup.tables.js';

/** Filas por pedido de restauración (el navegador manda cada tabla en lotes). */
export const RESTORE_BATCH = 300;

type Row = Record<string, unknown>;
// Acceso genérico a los delegados de Prisma por nombre (las tablas vienen de BACKUP_TABLES).
type Delegate = {
  findMany(args: unknown): Promise<Row[]>;
  createMany(args: { data: Row[]; skipDuplicates: boolean }): Promise<{ count: number }>;
};

const uuid = z.uuid();
const COL: Record<ColType, z.ZodType> = {
  uuid,
  'uuid?': uuid.nullable(),
  str: z.string().min(1).max(200),
  'str?': z.string().max(200).nullable(),
  int: z.number().int(),
  'int?': z.number().int().nullable(),
  bool: z.boolean(),
  date: z.iso.datetime().or(z.iso.date()),
  'date?': z.iso.datetime().or(z.iso.date()).nullable(),
};

/** Esquema de una fila: columnas en claro permitidas + payload cifrado (base64) + versión de clave. */
function rowSchema(t: BackupTable) {
  const shape: Record<string, z.ZodType> = { payload: z.base64().max(256 * 1024), keyVersion: z.number().int().positive() };
  for (const [col, type] of Object.entries(t.cols)) shape[col] = type.endsWith('?') ? COL[type].optional().transform((v) => v ?? null) : COL[type];
  return z.object(shape).strip();
}

export const restoreSchema = z.object({
  table: z.enum(Object.keys(BACKUP_TABLES) as [string, ...string[]]),
  rows: z.array(z.record(z.string(), z.unknown())).min(1).max(RESTORE_BATCH),
});
export type RestoreInput = z.infer<typeof restoreSchema>;

const toJson = (row: Row, t: BackupTable) => {
  const out: Row = {};
  for (const col of Object.keys(t.cols)) {
    const v = row[col];
    out[col] = v instanceof Date ? v.toISOString() : (v ?? null);
  }
  out['payload'] = Buffer.from(row['payload'] as Uint8Array).toString('base64');
  out['keyVersion'] = row['keyVersion'];
  return out;
};

/**
 * Respaldo del hogar para exportar e importar. El servidor solo mueve filas CIFRADAS: el
 * navegador descifra al exportar y vuelve a cifrar (con la clave de este hogar) al importar.
 */
@Injectable()
export class BackupService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly access: HouseholdAccessService,
  ) {}

  private delegate(t: BackupTable): Delegate {
    return (this.prisma as unknown as Record<string, Delegate>)[t.delegate];
  }

  async export(householdId: string, userId: string) {
    const { currentKeyVersion } = await this.access.require(householdId, userId, 'read');
    const tables: Record<string, Row[]> = {};
    for (const [name, t] of Object.entries(BACKUP_TABLES)) {
      const select = Object.fromEntries([...Object.keys(t.cols), 'payload', 'keyVersion'].map((c) => [c, true]));
      const rows = await this.delegate(t).findMany({ where: { householdId, deletedAt: null }, select });
      // Activos sin payload (no deberían existir en un hogar) no se pueden respaldar
      tables[name] = rows.filter((r) => r['payload'] != null).map((r) => toJson(r, t));
    }
    return { format: 'commit-backup-raw', version: 1, householdId, currentKeyVersion, exportedAt: new Date().toISOString(), tables };
  }

  async restore(householdId: string, userId: string, input: RestoreInput) {
    const { currentKeyVersion } = await this.access.require(householdId, userId, 'write');
    const t = BACKUP_TABLES[input.table];
    const schema = rowSchema(t);
    const rows: Row[] = [];
    for (const [i, raw] of input.rows.entries()) {
      const parsed = schema.safeParse(raw);
      if (!parsed.success) throw new BadRequestException(`${input.table}[${i}]: ${parsed.error.issues[0]?.path.join('.')} ${parsed.error.issues[0]?.message}`);
      const row = parsed.data as Row;
      if (row['keyVersion'] !== currentKeyVersion) throw new BadRequestException(`${input.table}[${i}]: cifrado con una versión de clave que no es la actual`);
      rows.push(row);
    }

    await this.remapUsers(householdId, userId, t, rows);
    await this.checkRefs(householdId, input.table, t, rows);

    const data = rows.map((r) => {
      const out: Row = { householdId, payload: Buffer.from(r['payload'] as string, 'base64'), keyVersion: r['keyVersion'] };
      for (const [col, type] of Object.entries(t.cols)) {
        const v = r[col];
        // createdAt tiene valor por defecto en la base: si el respaldo no lo trae, se omite
        if (col === 'createdAt' && v == null) continue;
        out[col] = type.startsWith('date') && typeof v === 'string' ? new Date(v) : v;
      }
      return out;
    });
    try {
      const { count } = await this.delegate(t).createMany({ data, skipDuplicates: true });
      return { inserted: count, skipped: rows.length - count };
    } catch (e) {
      // Valores de enum inválidos u otras restricciones: el lote no se aplica
      throw new BadRequestException(`${input.table}: no se pudo restaurar (${(e as Error).message.split('\n').at(-1)?.slice(0, 160)})`);
    }
  }

  /** Personas que no son miembros activos del hogar destino: quien restaura, o vacío. */
  private async remapUsers(householdId: string, userId: string, t: BackupTable, rows: Row[]) {
    if (!t.users) return;
    const members = new Set(
      (await this.prisma.householdMember.findMany({ where: { householdId, status: 'ACTIVE' }, select: { userId: true } })).map((m) => m.userId),
    );
    for (const row of rows) {
      for (const [col, mode] of Object.entries(t.users)) {
        const v = row[col] as string | null;
        if (v && !members.has(v)) row[col] = mode === 'self' ? userId : null;
      }
    }
  }

  /** Toda referencia tiene que existir en ESTE hogar (o en el mismo lote, si es de la misma tabla). */
  private async checkRefs(householdId: string, table: string, t: BackupTable, rows: Row[]) {
    for (const [col, ref] of Object.entries(t.refs ?? {})) {
      const wanted = new Set(rows.map((r) => r[col]).filter((v): v is string => typeof v === 'string'));
      if (t.selfRef === col) for (const r of rows) wanted.delete(r[t.id] as string);
      if (wanted.size === 0) continue;
      const target = BACKUP_TABLES[ref.table];
      const where = ref.allowGlobal ? { [target.id]: { in: [...wanted] }, OR: [{ householdId }, { householdId: null }] } : { [target.id]: { in: [...wanted] }, householdId };
      const found = await this.delegate(target).findMany({ where, select: { [target.id]: true } });
      if (found.length !== wanted.size) {
        const have = new Set(found.map((f) => f[target.id]));
        const missing = [...wanted].find((id) => !have.has(id));
        throw new BadRequestException(`${table}.${col}: ${missing} no existe en este hogar (restaura antes ${ref.table})`);
      }
    }
  }
}
