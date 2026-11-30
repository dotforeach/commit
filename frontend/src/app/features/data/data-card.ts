import { Component, computed, inject, signal } from '@angular/core';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatCheckboxModule } from '@angular/material/checkbox';
import { MatIconModule } from '@angular/material/icon';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { TranslocoDirective, TranslocoService } from '@jsverse/transloco';
import { HouseholdContextService } from '../../core/households/household-context.service';
import { countRows, InvalidBackupError, parseBackup, type PortableBackup } from './backup-codec';
import { DataTransferService, type ImportResult } from './data-transfer.service';
import { buildExport, EXPORT_FORMATS, type ExportFormat, type ReportLabels } from './export-files';
import { buildReport } from './report';

/** Ajustes → Tus datos: exportar (JSON, Excel y/o PDF) e importar un respaldo JSON. */
@Component({
  selector: 'app-data-card',
  imports: [TranslocoDirective, MatButtonModule, MatCardModule, MatCheckboxModule, MatIconModule, MatProgressBarModule],
  styles: `
    .formats { display: flex; flex-wrap: wrap; gap: 4px 16px; margin: 4px 0 8px; }
    .notice { display: flex; gap: 10px; align-items: flex-start; margin: 8px 0 12px; padding: 12px 14px; border-radius: 12px; background: var(--mat-sys-secondary-container); color: var(--mat-sys-on-secondary-container); font: var(--mat-sys-body-medium); }
    .notice.warn { background: var(--mat-sys-error-container); color: var(--mat-sys-on-error-container); }
    .notice mat-icon { flex: none; }
    .actions { display: flex; flex-wrap: wrap; gap: 8px; align-items: center; }
    .summary { margin: 8px 0; padding-left: 18px; font: var(--mat-sys-body-small); color: var(--mat-sys-on-surface-variant); }
    .meta { color: var(--mat-sys-on-surface-variant); font: var(--mat-sys-body-small); }
    h3 { margin: 20px 0 4px; font: var(--mat-sys-title-small); }
    .error { color: var(--mat-sys-error); }
    input[type='file'] { display: none; }
  `,
  template: `
    <ng-container *transloco="let t; prefix: 'data'">
      <mat-card appearance="outlined" class="block" data-testid="data-card">
        <mat-card-header>
          <mat-icon mat-card-avatar fontSet="material-symbols-outlined" aria-hidden="true">database</mat-icon>
          <mat-card-title>{{ t('title') }}</mat-card-title>
          <mat-card-subtitle>{{ t('subtitle') }}</mat-card-subtitle>
        </mat-card-header>
        <mat-card-content>
          <div class="notice" role="note" data-testid="data-json-notice">
            <mat-icon fontSet="material-symbols-outlined" aria-hidden="true">info</mat-icon>
            <span>{{ t('jsonNotice') }}</span>
          </div>

          <h3>{{ t('export.title') }}</h3>
          <div class="formats" role="group" [attr.aria-label]="t('export.formats')">
            <mat-checkbox [checked]="allSelected()" [indeterminate]="someSelected()" (change)="toggleAll($event.checked)" data-testid="format-all">{{ t('export.all') }}</mat-checkbox>
            @for (f of formats; track f) {
              <mat-checkbox [checked]="selected().has(f)" (change)="toggle(f, $event.checked)" [attr.data-testid]="'format-' + f">{{ t('export.format.' + f) }}</mat-checkbox>
            }
          </div>
          @if (selected().size > 0 && !selected().has('json')) {
            <p class="notice warn" role="alert" data-testid="data-no-json">
              <mat-icon fontSet="material-symbols-outlined" aria-hidden="true">warning</mat-icon><span>{{ t('export.noJson') }}</span>
            </p>
          }
          <div class="actions">
            <button mat-flat-button type="button" [disabled]="selected().size === 0 || busy()" (click)="exportData()" data-testid="data-export">
              <mat-icon fontSet="material-symbols-outlined" aria-hidden="true">download</mat-icon>
              {{ selected().size > 1 ? t('export.buttonZip') : t('export.button') }}
            </button>
          </div>
          <p class="meta">{{ t('export.privacy') }}</p>

          <h3>{{ t('import.title') }}</h3>
          @if (!hh.canWrite()) {
            <p class="meta">{{ t('import.readOnly') }}</p>
          } @else {
            <p class="meta">{{ t('import.body') }}</p>
            <input #file type="file" accept=".json,application/json" (change)="pick(file)" data-testid="data-import-file" />
            <div class="actions">
              <button mat-stroked-button type="button" [disabled]="busy()" (click)="file.click()">
                <mat-icon fontSet="material-symbols-outlined" aria-hidden="true">upload_file</mat-icon>{{ t('import.choose') }}
              </button>
            </div>
            @if (importError()) { <p class="error" role="alert" data-testid="data-import-error">{{ t('import.errors.' + importError()) }}</p> }
            @if (pending(); as b) {
              <p data-testid="data-import-summary">{{ t('import.summary', { date: b.exportedAt.slice(0, 10), app: b.app }) }}</p>
              <ul class="summary">
                @for (c of pendingCounts(); track c.table) { <li>{{ t('tables.' + c.table) }}: {{ c.count }}</li> }
              </ul>
              <p class="meta">{{ t('import.howItWorks') }}</p>
              <div class="actions">
                <button mat-flat-button type="button" [disabled]="busy()" (click)="importData(b)" data-testid="data-import">{{ t('import.button') }}</button>
                <button mat-button type="button" [disabled]="busy()" (click)="pending.set(null)">{{ t('import.cancel') }}</button>
              </div>
            }
          }

          @if (progress() !== null) {
            <mat-progress-bar mode="determinate" [value]="progress()" />
          } @else if (busy()) {
            <mat-progress-bar mode="indeterminate" />
          }
          @if (result(); as r) {
            <p role="status" data-testid="data-import-result">{{ t('import.done', { inserted: r.inserted, skipped: r.skipped + r.merged }) }}</p>
            <button mat-flat-button type="button" (click)="reload()">{{ t('import.reload') }}</button>
          }
          @if (exportError()) { <p class="error" role="alert">{{ t('export.error') }}</p> }
        </mat-card-content>
      </mat-card>
    </ng-container>
  `,
})
export class DataCard {
  readonly hh = inject(HouseholdContextService);
  private readonly transfer = inject(DataTransferService);
  private readonly transloco = inject(TranslocoService);

  readonly formats = EXPORT_FORMATS;
  readonly selected = signal(new Set<ExportFormat>(EXPORT_FORMATS));
  readonly allSelected = computed(() => this.selected().size === EXPORT_FORMATS.length);
  readonly someSelected = computed(() => this.selected().size > 0 && !this.allSelected());
  readonly busy = signal(false);
  readonly progress = signal<number | null>(null);
  readonly exportError = signal(false);
  readonly importError = signal<string | null>(null);
  readonly pending = signal<PortableBackup | null>(null);
  readonly pendingCounts = computed(() => (this.pending() ? countRows(this.pending()!) : []));
  readonly result = signal<ImportResult | null>(null);

  toggle(f: ExportFormat, on: boolean) {
    this.selected.update((s) => {
      const next = new Set(s);
      if (on) next.add(f);
      else next.delete(f);
      return next;
    });
  }

  toggleAll(on: boolean) {
    this.selected.set(new Set(on ? EXPORT_FORMATS : []));
  }

  async exportData() {
    this.busy.set(true);
    this.exportError.set(false);
    try {
      const backup = await this.transfer.exportBackup();
      const t = (k: string) => this.transloco.translate(`data.report.${k}`);
      const report = buildReport(backup, { uncategorized: t('uncategorized'), other: t('other') });
      // Tipos legibles (los del respaldo JSON quedan como códigos, que es lo que se importa)
      const label = (prefix: string, code: string) => {
        const key = `${prefix}.${code}`;
        const v = this.transloco.translate(key);
        return v === key ? code : v;
      };
      report.accounts = report.accounts.map((a) => ({ ...a, type: label('accounts.types', a.type) }));
      report.rows = report.rows.map((r) => ({ ...r, type: label('transactions.types', r.type) }));
      const labels = this.transloco.translateObject('data.report') as ReportLabels;
      const file = await buildExport(backup, report, [...this.selected()], labels);
      download(file.name, file.blob);
    } catch {
      this.exportError.set(true);
    } finally {
      this.busy.set(false);
    }
  }

  async pick(input: HTMLInputElement) {
    const file = input.files?.[0];
    input.value = '';
    this.result.set(null);
    this.importError.set(null);
    if (!file) return;
    if (!/\.json$/i.test(file.name) && file.type !== 'application/json') {
      this.importError.set('onlyJson');
      return;
    }
    try {
      this.pending.set(parseBackup(await file.text()));
    } catch (e) {
      this.importError.set(e instanceof InvalidBackupError ? e.message : 'not-json');
    }
  }

  async importData(backup: PortableBackup) {
    this.busy.set(true);
    this.importError.set(null);
    this.progress.set(0);
    try {
      const r = await this.transfer.importBackup(backup, (p) => this.progress.set(p.total ? Math.round((p.done / p.total) * 100) : 100));
      this.result.set(r);
      this.pending.set(null);
    } catch {
      this.importError.set('failed');
    } finally {
      this.busy.set(false);
      this.progress.set(null);
    }
  }

  /** Lo importado se ve al recargar (cada sección vuelve a leer y descifrar sus datos). */
  reload() {
    location.reload();
  }
}

function download(name: string, blob: Blob) {
  const url = URL.createObjectURL(blob);
  const a = document.createElement('a');
  a.href = url;
  a.download = name;
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 10_000);
}
