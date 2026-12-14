import { Component, computed, inject, signal } from '@angular/core';
import { FormBuilder, ReactiveFormsModule, Validators, type AbstractControl, type ValidationErrors } from '@angular/forms';
import { MatButtonModule } from '@angular/material/button';
import { MatDatepickerModule } from '@angular/material/datepicker';
import { MAT_DIALOG_DATA, MatDialogModule, MatDialogRef } from '@angular/material/dialog';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatInputModule } from '@angular/material/input';
import { MatProgressSpinnerModule } from '@angular/material/progress-spinner';
import { MatSelectModule } from '@angular/material/select';
import { TranslocoDirective, TranslocoService } from '@jsverse/transloco';
import { toIsoDate } from '../../../core/dates/dates';
import { compareDecimals, parseDecimalInput, toInputValue } from '../../../core/money/decimal';
import { AccountsService } from '../../accounts/accounts.service';
import { CategoriesService } from '../../categories/categories.service';
import { amortizationSchedule, suggestSplit, toMoney } from '../debt-math';
import type { BreakdownDraft, Debt, DebtPayment } from '../debt.model';
import { DebtsService } from '../debts.service';
import { CHARGE_FIELDS, LOAN_KINDS, principalOf, type ChargeField } from '../payment-breakdown';

const positive = (c: AbstractControl<string>): ValidationErrors | null => {
  const v = parseDecimalInput(c.value ?? '');
  if (v === null) return { decimal: true };
  return compareDecimals(v, '0') <= 0 ? { positive: true } : null;
};

/** Con la deuda sola registra un pago; con un pago, corrige en qué se fue. */
export type PaymentDialogData = Debt | { debt: Debt; payment: DebtPayment };

@Component({
  selector: 'app-payment-dialog',
  imports: [ReactiveFormsModule, TranslocoDirective, MatButtonModule, MatDatepickerModule, MatDialogModule, MatFormFieldModule, MatInputModule, MatProgressSpinnerModule, MatSelectModule],
  templateUrl: './payment-dialog.html',
  styleUrl: '../../transactions/transaction-dialog/transaction-dialog.scss',
})
export class PaymentDialog {
  private readonly debts = inject(DebtsService);
  private readonly ref = inject(MatDialogRef<PaymentDialog>);
  private readonly categories = inject(CategoriesService);
  private readonly transloco = inject(TranslocoService);
  private readonly data = inject<PaymentDialogData>(MAT_DIALOG_DATA);
  readonly debt = 'payment' in this.data ? this.data.debt : this.data;
  readonly editing = 'payment' in this.data ? this.data.payment : null;
  private readonly accountsSvc = inject(AccountsService);
  readonly accounts = computed(() =>
    this.accountsSvc.active().filter((a) => a.currency === this.debt.currency && a.type !== 'CREDIT_CARD' && a.type !== 'LOAN'),
  );

  /** FECI, seguros, etc.: en préstamos, o si el pago ya los tiene. */
  readonly extras = CHARGE_FIELDS.filter((f) => f !== 'interestPart');
  private readonly hasExtras = this.extras.some((f) => !!this.editing?.[f]);
  readonly offersExtras = LOAN_KINDS.includes(this.debt.kind) || this.hasExtras;
  readonly showExtras = signal(this.hasExtras);

  readonly busy = signal(false);
  readonly error = signal<string | null>(null);
  private readonly balance = Number(this.debts.balance(this.debt));
  private readonly rate = Number(this.debt.annualRate ?? 0);

  /** Cuota sugerida: la del cronograma (siguiente pago) o el mínimo informado. */
  private readonly suggested = (() => {
    if (this.debt.minimumPayment) return this.debt.minimumPayment;
    if (this.debt.termMonths) {
      const row = amortizationSchedule(Number(this.debt.originalAmount), this.rate, this.debt.termMonths, this.debt.amortization)[this.debt.payments.length];
      if (row) return toMoney(Math.min(row.payment, this.balance + this.balance * (this.rate / 12)));
    }
    return '';
  })();

  readonly form = inject(FormBuilder).nonNullable.group({
    date: [new Date(), Validators.required],
    accountId: ['', this.editing ? [] : Validators.required],
    amount: [this.editing?.amount ?? (this.suggested ? toInputValue(this.suggested) : ''), positive],
    interestPart: [this.editing?.interestPart ?? ''],
    feciPart: [this.editing?.feciPart ?? ''],
    insurancePart: [this.editing?.insurancePart ?? ''],
    deferredPart: [this.editing?.deferredPart ?? ''],
    lateFeePart: [this.editing?.lateFeePart ?? ''],
  });

  constructor() {
    if (this.editing) return;
    const first = this.accountsSvc.active().find((a) => a.currency === this.debt.currency && a.type !== 'CREDIT_CARD' && a.type !== 'LOAN');
    if (first) this.form.controls.accountId.setValue(first.id);
    this.suggestInterest();
    this.form.controls.amount.valueChanges.subscribe(() => this.suggestInterest());
  }

  /** Propone el interés del mes sobre el saldo, sin pisar el que la persona ya escribió. */
  private suggestInterest() {
    const control = this.form.controls.interestPart;
    if (control.dirty) return;
    const amount = parseDecimalInput(this.form.controls.amount.value);
    const interest = amount && this.rate ? toMoney(suggestSplit(this.balance, this.rate, Number(amount)).interest) : '0';
    control.setValue(toInputValue(interest), { emitEvent: false });
  }

  /** Lo escrito en cada concepto; vacío es "no aplica" y null, un monto inválido. */
  private charge(field: ChargeField): string | null {
    const raw = this.form.controls[field].value.trim();
    return raw ? parseDecimalInput(raw) : '0';
  }

  principal(): string {
    const amount = this.editing?.amount ?? parseDecimalInput(this.form.controls.amount.value) ?? '0';
    return principalOf(amount, Object.fromEntries(CHARGE_FIELDS.map((f) => [f, this.charge(f)])));
  }

  invalidSplit() {
    const invalid = CHARGE_FIELDS.some((f) => {
      const v = this.charge(f);
      return v === null || compareDecimals(v, '0') < 0;
    });
    return invalid || compareDecimals(this.principal(), '0') < 0;
  }

  private breakdown(): BreakdownDraft {
    const optional = (f: ChargeField) => (this.form.controls[f].value.trim() ? this.charge(f) : null);
    return {
      principalPart: this.principal(),
      interestPart: this.charge('interestPart'),
      feciPart: optional('feciPart'),
      insurancePart: optional('insurancePart'),
      deferredPart: optional('deferredPart'),
      lateFeePart: optional('lateFeePart'),
    };
  }

  async save() {
    if (this.form.invalid || this.invalidSplit() || this.busy()) return;
    this.busy.set(true);
    this.error.set(null);
    try {
      if (this.editing) {
        await this.debts.updateBreakdown(this.debt, this.editing, this.breakdown());
        await this.debts.syncStatus(this.debt.id);
      } else {
        await this.register();
      }
      this.ref.close(true);
    } catch {
      this.error.set('errors.generic');
    } finally {
      this.busy.set(false);
    }
  }

  private register() {
    const v = this.form.getRawValue();
    const category = this.categories.categories().find((c) => c.systemKey === 'debt.payments');
    return this.debts.addPayment(this.debt, {
      date: toIsoDate(v.date),
      accountId: v.accountId,
      categoryId: category?.id ?? null,
      amount: parseDecimalInput(v.amount)!,
      ...this.breakdown(),
      description: this.transloco.translate('debts.payment.description', { name: this.debt.name }),
    });
  }
}
