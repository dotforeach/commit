import { DatePipe } from '@angular/common';
import { Component, Injector, computed, inject } from '@angular/core';
import { MatButtonModule } from '@angular/material/button';
import { MAT_DIALOG_DATA, MatDialog, MatDialogModule } from '@angular/material/dialog';
import { TranslocoDirective } from '@jsverse/transloco';
import { CurrenciesService } from '../../../core/currencies/currencies.service';
import { HouseholdContextService } from '../../../core/households/household-context.service';
import { formatMoney } from '../../../core/money/decimal';
import { AccountsService } from '../../accounts/accounts.service';
import { AttachmentsDialog } from '../../attachments/attachments-dialog';
import { AttachmentsService, type AttachmentOwner } from '../../attachments/attachments.service';
import { TransactionsService } from '../../transactions/transactions.service';
import type { Debt, DebtPayment } from '../debt.model';
import { DebtsService } from '../debts.service';
import { breakdownOf } from '../payment-breakdown';
import { PaymentDialog } from '../payment-dialog/payment-dialog';
import { ScheduleDialog } from '../schedule-dialog/schedule-dialog';

/** Todo lo de una deuda (activa o cerrada): sus datos, en qué se fue lo pagado y cada pago. */
@Component({
  selector: 'app-debt-detail-dialog',
  imports: [DatePipe, TranslocoDirective, MatButtonModule, MatDialogModule],
  templateUrl: './detail-dialog.html',
  styleUrl: './detail-dialog.scss',
})
export class DebtDetailDialog {
  private readonly debts = inject(DebtsService);
  private readonly accounts = inject(AccountsService);
  private readonly transactions = inject(TransactionsService);
  private readonly currencies = inject(CurrenciesService);
  private readonly dialog = inject(MatDialog);
  private readonly injector = inject(Injector);
  readonly attachments = inject(AttachmentsService);
  readonly household = inject(HouseholdContextService);
  private readonly initial = inject<Debt>(MAT_DIALOG_DATA);

  /** La versión vigente: cambia al corregir un desglose. */
  readonly debt = computed(() => this.debts.debts().find((d) => d.id === this.initial.id) ?? this.initial);
  readonly balance = computed(() => this.debts.balance(this.debt()));
  readonly totals = computed(() => breakdownOf(this.debt().payments));
  /** Los más recientes primero. */
  readonly payments = computed(() =>
    [...this.debt().payments].reverse().map((p) => ({ payment: p, account: this.accountName(p), parts: breakdownOf([p]) })),
  );
  readonly rate = computed(() => {
    const rate = this.debt().annualRate;
    return rate ? `${Math.round(Number(rate) * 10000) / 100}%` : null;
  });

  constructor() {
    void this.attachments.load().catch(() => undefined);
  }

  openAttachments(owner: AttachmentOwner, title: string) {
    this.dialog.open(AttachmentsDialog, { data: { owner, title }, injector: this.injector, maxHeight: '90vh' });
  }

  openReceipts(transactionId: string, payment: DebtPayment) {
    const [year, month, day] = payment.date.split('-').map(Number);
    this.openAttachments({ transactionId }, `${this.debt().name} · ${day}/${month}/${year}`);
  }

  money(amount: string) {
    return formatMoney(amount, this.currencies.get(this.debt().currency));
  }

  private accountName(payment: DebtPayment) {
    const tx = this.transactions.transactions().find((t) => t.id === payment.transactionId);
    return this.accounts.accounts().find((a) => a.id === tx?.accountId)?.name ?? null;
  }

  editBreakdown(payment: DebtPayment) {
    this.dialog.open(PaymentDialog, { data: { debt: this.debt(), payment }, injector: this.injector, maxHeight: '90vh' });
  }

  schedule() {
    this.dialog.open(ScheduleDialog, { data: this.debt(), maxHeight: '90vh' });
  }
}
