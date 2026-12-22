import { HttpErrorResponse } from '@angular/common/http';
import { Component, computed, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { MatButtonModule } from '@angular/material/button';
import { MAT_DIALOG_DATA, MatDialogModule, MatDialogRef } from '@angular/material/dialog';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatInputModule } from '@angular/material/input';
import { MatSelectModule } from '@angular/material/select';
import { TranslocoDirective } from '@jsverse/transloco';
import { CurrenciesService } from '../../core/currencies/currencies.service';
import { todayIso } from '../../core/dates/dates';
import { formatMoney } from '../../core/money/decimal';
import { AccountsService } from '../accounts/accounts.service';
import { TransactionsService } from '../transactions/transactions.service';
import { documentTotals } from './business-math';
import { docNumber, type BusinessDocument } from './business.model';
import { BusinessService } from './business.service';

/** Marcar un documento de cobro como pagado, y de paso registrar el ingreso en una cuenta. */
@Component({
  selector: 'app-pay-dialog',
  imports: [FormsModule, TranslocoDirective, MatButtonModule, MatDialogModule, MatFormFieldModule, MatInputModule, MatSelectModule],
  styleUrl: '../transactions/transaction-dialog/transaction-dialog.scss',
  template: `
    <ng-container *transloco="let t; prefix: 'negocio'">
      <h2 mat-dialog-title>{{ t('pay.title') }}</h2>
      <mat-dialog-content>
        <div class="fields">
          <p>{{ t('pay.intro', { total: total() }) }}</p>
          <mat-form-field><mat-label>{{ t('pay.date') }}</mat-label><input matInput type="date" [(ngModel)]="date" /></mat-form-field>
          <mat-form-field>
            <mat-label>{{ t('pay.account') }}</mat-label>
            <mat-select [(ngModel)]="accountId" data-testid="pay-account">
              <mat-option [value]="null">{{ t('pay.noAccount') }}</mat-option>
              @for (a of eligible(); track a.id) { <mat-option [value]="a.id">{{ a.name }}</mat-option> }
            </mat-select>
            <mat-hint>{{ t('pay.hint') }}</mat-hint>
          </mat-form-field>
        </div>
        @if (error()) {
          <p class="error" role="alert">{{ t(error()!) }}</p>
        }
      </mat-dialog-content>
      <mat-dialog-actions align="end">
        <button mat-button mat-dialog-close>{{ t('cancel') }}</button>
        <button mat-flat-button [disabled]="busy()" (click)="save()" data-testid="pay-confirm">{{ t('pay.confirm') }}</button>
      </mat-dialog-actions>
    </ng-container>
  `,
})
export class PayDialog {
  readonly doc = inject<BusinessDocument>(MAT_DIALOG_DATA);
  private readonly ref = inject(MatDialogRef<PayDialog, boolean>);
  private readonly business = inject(BusinessService);
  private readonly accounts = inject(AccountsService);
  private readonly transactions = inject(TransactionsService);
  private readonly currencies = inject(CurrenciesService);

  readonly busy = signal(false);
  readonly error = signal<string | null>(null);
  date = todayIso();
  accountId: string | null = null;
  readonly eligible = computed(() => this.accounts.accounts().filter((a) => a.currency === this.doc.currency && !a.archived && !a.creditCard));
  readonly total = computed(() => formatMoney(documentTotals(this.doc.items).total, this.currencies.get(this.doc.currency)));

  constructor() {
    void this.accounts.load();
  }

  async save() {
    this.busy.set(true);
    this.error.set(null);
    try {
      if (this.accountId) {
        await this.transactions.createSingle({
          type: 'INCOME',
          accountId: this.accountId,
          categoryId: null,
          date: this.date,
          amount: documentTotals(this.doc.items).total,
          description: `${this.doc.client.name} · ${docNumber(this.doc.number)}`,
          notes: null,
        });
      }
      await this.business.setStatus(this.doc, 'PAID', { paidAt: this.date });
      this.ref.close(true);
    } catch (e) {
      this.error.set(e instanceof HttpErrorResponse && e.status === 403 ? 'errors.plan' : e instanceof HttpErrorResponse && e.status === 409 ? 'errors.conflict' : 'errors.generic');
    } finally {
      this.busy.set(false);
    }
  }
}
