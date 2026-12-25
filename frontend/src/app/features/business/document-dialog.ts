import { HttpErrorResponse } from '@angular/common/http';
import { Component, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { MatButtonModule } from '@angular/material/button';
import { MAT_DIALOG_DATA, MatDialogModule, MatDialogRef } from '@angular/material/dialog';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatIconModule } from '@angular/material/icon';
import { MatInputModule } from '@angular/material/input';
import { MatSelectModule } from '@angular/material/select';
import { TranslocoDirective } from '@jsverse/transloco';
import { CurrenciesService } from '../../core/currencies/currencies.service';
import { todayIso } from '../../core/dates/dates';
import { HouseholdContextService } from '../../core/households/household-context.service';
import { formatMoney } from '../../core/money/decimal';
import { documentTotals, isFilledItem } from './business-math';
import { emptyItem, type BusinessDocument, type DocItem, type DocKind } from './business.model';
import { BusinessService } from './business.service';

export interface DocumentDialogData {
  /** Fechas iniciales de un documento nuevo (si vienen dadas). */
  issueDate?: string;
  dueDate?: string | null;
  kind: DocKind;
  /** Para editar un borrador. */
  doc?: BusinessDocument | null;
  /** Para crear a partir de otro documento (cotización → factura). */
  from?: BusinessDocument | null;
}

const addDays = (iso: string, days: number) => {
  const d = new Date(`${iso}T12:00:00`);
  d.setDate(d.getDate() + days);
  return d.toISOString().slice(0, 10);
};

/** Editor de un borrador: cliente, líneas, notas. Los importes se calculan en vivo. */
@Component({
  selector: 'app-document-dialog',
  imports: [FormsModule, TranslocoDirective, MatButtonModule, MatDialogModule, MatFormFieldModule, MatIconModule, MatInputModule, MatSelectModule],
  styleUrl: '../transactions/transaction-dialog/transaction-dialog.scss',
  styles: `
    .fields { min-width: min(760px, 90vw); }
    .item { display: grid; grid-template-columns: 3fr 1fr 1.3fr 1fr 1fr auto; gap: 8px; align-items: start; }
    @media (max-width: 700px) { .item { grid-template-columns: 1fr 1fr; } .item > :first-child { grid-column: 1 / -1; } }
    .totals { text-align: right; margin: 8px 0; font: var(--mat-sys-body-large); }
    .totals strong { font: var(--mat-sys-title-large); }
  `,
  template: `
    <ng-container *transloco="let t; prefix: 'negocio'">
      <h2 mat-dialog-title>{{ t((data.doc ? 'edit.' : 'new.') + data.kind) }}</h2>
      <mat-dialog-content>
        <div class="fields">
          <div class="row">
            <mat-form-field>
              <mat-label>{{ t('doc.client') }}</mat-label>
              <mat-select [(ngModel)]="clientId" (selectionChange)="pickClient()" data-testid="doc-client">
                <mat-option [value]="null">{{ t('doc.noClient') }}</mat-option>
                @for (c of business.clients(); track c.id) { <mat-option [value]="c.id">{{ c.name }}</mat-option> }
              </mat-select>
            </mat-form-field>
            <mat-form-field>
              <mat-label>{{ t('doc.currency') }}</mat-label>
              <mat-select [(ngModel)]="currency">
                @for (c of currencies.list.value(); track c.code) { <mat-option [value]="c.code">{{ c.code }}</mat-option> }
              </mat-select>
            </mat-form-field>
          </div>
          @if (!clientId) {
            <mat-form-field><mat-label>{{ t('doc.clientName') }}</mat-label><input matInput maxlength="120" [(ngModel)]="clientName" data-testid="doc-client-name" /></mat-form-field>
          }
          <div class="row">
            <mat-form-field><mat-label>{{ t('doc.issueDate') }}</mat-label><input matInput type="date" [(ngModel)]="issueDate" /></mat-form-field>
            <mat-form-field><mat-label>{{ data.kind === 'QUOTE' ? t('doc.validUntil') : t('doc.dueDate') }}</mat-label><input matInput type="date" [(ngModel)]="dueDate" /></mat-form-field>
          </div>

          <h3>{{ t('doc.items') }}</h3>
          @for (it of items(); track $index; let i = $index) {
            <div class="item">
              <mat-form-field><mat-label>{{ t('item.description') }}</mat-label><input matInput maxlength="200" [(ngModel)]="it.description" (ngModelChange)="touch()" [attr.data-testid]="'item-desc-' + i" /></mat-form-field>
              <mat-form-field><mat-label>{{ t('item.quantity') }}</mat-label><input matInput inputmode="decimal" [(ngModel)]="it.quantity" (ngModelChange)="touch()" /></mat-form-field>
              <mat-form-field><mat-label>{{ t('item.unitPrice') }}</mat-label><input matInput inputmode="decimal" [(ngModel)]="it.unitPrice" (ngModelChange)="touch()" [attr.data-testid]="'item-price-' + i" /></mat-form-field>
              <mat-form-field><mat-label>{{ t('item.discount') }}</mat-label><input matInput inputmode="decimal" [(ngModel)]="it.discountPct" (ngModelChange)="touch()" /><span matTextSuffix>%</span></mat-form-field>
              <mat-form-field><mat-label>{{ t('item.tax') }}</mat-label><input matInput inputmode="decimal" [(ngModel)]="it.taxPct" (ngModelChange)="touch()" /><span matTextSuffix>%</span></mat-form-field>
              <button mat-icon-button type="button" [attr.aria-label]="t('item.remove')" (click)="removeItem(i)" [disabled]="items().length === 1"><mat-icon fontSet="material-symbols-outlined">delete</mat-icon></button>
            </div>
          }
          <div><button mat-stroked-button type="button" (click)="addItem()" data-testid="item-add"><mat-icon fontSet="material-symbols-outlined">add</mat-icon>{{ t('item.add') }}</button></div>

          <div class="totals" data-testid="doc-totals">
            <div>{{ t('doc.subtotal') }}: {{ money(totals().subtotal) }}</div>
            @if (totals().discount !== '0.00') { <div>{{ t('doc.discount') }}: -{{ money(totals().discount) }}</div> }
            <div>{{ t('doc.tax') }}: {{ money(totals().tax) }}</div>
            <div>{{ t('doc.total') }}: <strong>{{ money(totals().total) }}</strong></div>
          </div>

          <mat-form-field><mat-label>{{ t('doc.notes') }}</mat-label><textarea matInput rows="2" maxlength="1000" [(ngModel)]="notes"></textarea></mat-form-field>
          <mat-form-field><mat-label>{{ t('doc.terms') }}</mat-label><textarea matInput rows="2" maxlength="1000" [(ngModel)]="terms"></textarea></mat-form-field>
        </div>
        @if (error()) {
          <p class="error" role="alert">{{ t(error()!) }}</p>
        }
      </mat-dialog-content>
      <mat-dialog-actions align="end">
        <button mat-button mat-dialog-close>{{ t('cancel') }}</button>
        <button mat-flat-button [disabled]="!valid() || busy()" (click)="save()" data-testid="doc-save">{{ t('saveDraft') }}</button>
      </mat-dialog-actions>
    </ng-container>
  `,
})
export class DocumentDialog {
  readonly data = inject<DocumentDialogData>(MAT_DIALOG_DATA);
  private readonly ref = inject(MatDialogRef<DocumentDialog, BusinessDocument | null>);
  readonly business = inject(BusinessService);
  readonly currencies = inject(CurrenciesService);
  private readonly household = inject(HouseholdContextService);

  readonly busy = signal(false);
  readonly error = signal<string | null>(null);

  private readonly src = this.data.doc ?? this.data.from ?? null;
  private readonly issuer = this.business.issuer();
  clientId: string | null = this.src?.clientId ?? null;
  clientName = this.src?.client.name ?? '';
  currency = this.src?.currency ?? this.household.baseCurrency();
  issueDate = this.data.doc?.issueDate ?? this.data.issueDate ?? todayIso();
  dueDate: string | null = this.data.doc?.dueDate ?? this.data.dueDate ?? addDays(todayIso(), this.data.kind === 'QUOTE' ? 15 : 30);
  notes = this.src?.notes ?? '';
  terms = this.src?.terms ?? this.issuer?.defaultTerms ?? '';
  readonly items = signal<DocItem[]>(this.src ? this.src.items.map((i) => ({ ...i })) : [emptyItem(this.issuer?.defaultTaxPct ?? '0')]);
  private readonly tick = signal(0);

  readonly totals = computed(() => (this.tick(), documentTotals(this.items().filter(isFilledItem))));
  readonly valid = computed(() => (this.tick(), this.items().some(isFilledItem) && (this.clientId !== null || this.clientName.trim() !== '')));

  money = (amount: string) => formatMoney(amount, this.currencies.get(this.currency));
  touch() {
    this.tick.update((n) => n + 1);
  }
  addItem() {
    this.items.update((l) => [...l, emptyItem(this.issuer?.defaultTaxPct ?? '0')]);
  }
  removeItem(i: number) {
    this.items.update((l) => l.filter((_, j) => j !== i));
    this.touch();
  }
  pickClient() {
    const c = this.business.clients().find((x) => x.id === this.clientId);
    this.clientName = c?.name ?? this.clientName;
    this.touch();
  }

  async save() {
    this.busy.set(true);
    this.error.set(null);
    const c = this.business.clients().find((x) => x.id === this.clientId);
    const i = this.issuer;
    const draft = {
      kind: this.data.kind,
      clientId: this.clientId,
      issueDate: this.issueDate,
      dueDate: this.dueDate || null,
      currency: this.currency,
      issuer: { name: i?.name ?? '', taxId: i?.taxId ?? '', email: i?.email ?? '', phone: i?.phone ?? '', address: i?.address ?? '' },
      client: { name: c?.name ?? this.clientName.trim(), taxId: c?.taxId ?? '', email: c?.email ?? '', phone: c?.phone ?? '', address: c?.address ?? '' },
      items: this.items().filter(isFilledItem),
      notes: this.notes.trim(),
      terms: this.terms.trim(),
      paidAt: null,
      transactionId: null,
    };
    try {
      this.ref.close(this.data.doc ? await this.business.updateDocument(this.data.doc, draft) : await this.business.createDocument(draft));
    } catch (e) {
      this.error.set(e instanceof HttpErrorResponse && e.status === 403 ? 'errors.plan' : e instanceof HttpErrorResponse && e.status === 409 ? 'errors.conflict' : 'errors.generic');
    } finally {
      this.busy.set(false);
    }
  }
}
