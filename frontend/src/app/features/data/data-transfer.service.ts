import { HttpClient } from '@angular/common/http';
import { inject, Injectable } from '@angular/core';
import { firstValueFrom } from 'rxjs';
import { HouseholdContextService } from '../../core/households/household-context.service';
import { APP_VERSION } from '../../core/version';
import { BACKUP_TABLES, planImport, sealRows, toPortable, type PortableBackup, type RawBackup } from './backup-codec';

/** Filas por pedido al restaurar (el servidor acepta hasta 300). */
const BATCH = 300;

export interface ImportProgress {
  table: string;
  done: number;
  total: number;
}
export interface ImportResult {
  inserted: number;
  skipped: number;
  merged: number;
}

/**
 * Exportar e importar los datos del hogar. Todo el descifrado y el cifrado pasan en este
 * navegador: el servidor solo entrega y recibe filas cifradas.
 */
@Injectable({ providedIn: 'root' })
export class DataTransferService {
  private readonly http = inject(HttpClient);
  private readonly hh = inject(HouseholdContextService);

  private url() {
    const id = this.hh.householdId();
    if (!id) throw new Error('Sin hogar');
    return `/api/households/${id}/backup`;
  }

  private raw(): Promise<RawBackup> {
    return firstValueFrom(this.http.get<RawBackup>(this.url()));
  }

  /** Todos los datos del hogar, descifrados, en el formato portable de Commit. */
  async exportBackup(): Promise<PortableBackup> {
    return toPortable(await this.raw(), (table, id, payload, keyVersion) => this.hh.open(table, id, payload, keyVersion), {
      app: `Commit ${APP_VERSION}`,
      baseCurrency: this.hh.baseCurrency(),
    });
  }

  /** Restaura un respaldo en el hogar actual: crea lo que falta, sin duplicar lo existente. */
  async importBackup(backup: PortableBackup, onProgress?: (p: ImportProgress) => void): Promise<ImportResult> {
    const target = this.hh.householdId()!;
    const { tables, merged } = planImport(backup, await this.raw(), target);
    const total = BACKUP_TABLES.reduce((n, t) => n + (tables[t.name]?.length ?? 0), 0);
    let done = 0;
    const result: ImportResult = { inserted: 0, skipped: 0, merged };
    for (const { name } of BACKUP_TABLES) {
      const rows = tables[name] ?? [];
      for (let i = 0; i < rows.length; i += BATCH) {
        const sealed = await sealRows(name, rows.slice(i, i + BATCH), (table, id, data) => this.hh.seal(table, id, data));
        const r = await firstValueFrom(this.http.post<{ inserted: number; skipped: number }>(`${this.url()}/restore`, { table: name, rows: sealed }));
        result.inserted += r.inserted;
        result.skipped += r.skipped;
        done += sealed.length;
        onProgress?.({ table: name, done, total });
      }
    }
    return result;
  }
}
