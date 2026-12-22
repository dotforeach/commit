import { DatePipe, NgTemplateOutlet } from '@angular/common';
import { Component, Injector, computed, inject, signal, type OnInit } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatDialog } from '@angular/material/dialog';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatIconModule } from '@angular/material/icon';
import { MatMenuModule } from '@angular/material/menu';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { MatSelectModule } from '@angular/material/select';
import { MatSnackBar } from '@angular/material/snack-bar';
import { RouterLink } from '@angular/router';
import { TranslocoDirective, TranslocoService } from '@jsverse/transloco';
import { CurrenciesService } from '../../core/currencies/currencies.service';
import { fromIsoDate, monthOf, todayIso } from '../../core/dates/dates';
import { HouseholdContextService } from '../../core/households/household-context.service';
import { formatMoney } from '../../core/money/decimal';
import { confirmDialog } from '../../shared/confirm-dialog/confirm-dialog';
import { AccountsService } from '../accounts/accounts.service';
import { AttachmentsDialog } from '../attachments/attachments-dialog';
import { AttachmentsService } from '../attachments/attachments.service';
import { CategoriesService } from '../categories/categories.service';
import { totalsByCurrency } from './ledger';
import { RecurringService } from '../recurring/recurring.service';
import { InstallmentsService } from '../cards/installments.service';
import { DebtsService } from '../debts/debts.service';
import { TransactionDialog } from './transaction-dialog/transaction-dialog';
import { INFLOW_TYPES, type LedgerEntry, type Transaction } from './transaction.model';
import { TransactionsService } from './transactions.service';

function shiftMonth(month: string, delta: number): string {
  const [y, m] = month.split('-').map(Number);
  const d = new Date(y, m - 1 + delta, 1);
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}`;
}

@Component({
  selector: 'app-transactions-page',
  imports: [
    DatePipe,
    NgTemplateOutlet,
    FormsModule,
    RouterLink,
    TranslocoDirective,
    MatButtonModule,
    MatCardModule,
    MatFormFieldModule,
    MatIconModule,
    MatMenuModule,
    MatProgressBarModule,
    MatSelectModule,
  ],
  templateUrl: './transactions-page.html',
  styleUrl: './transactions-page.scss',
})
export class TransactionsPage implements OnInit {
  readonly transactions = inject(TransactionsService);
  readonly accounts = inject(AccountsService);
  readonly categories = inject(CategoriesService);
  readonly household = inject(HouseholdContextService);
  private readonly currencies = inject(CurrenciesService);
  private readonly dialog = inject(MatDialog);
  private readonly snack = inject(MatSnackBar);
  private readonly transloco = inject(TranslocoService);
  /** El injector de la ruta tiene los providers del datepicker (DATE_PROVIDERS); MatDialog usaría el raíz. */
  private readonly injector = inject(Injector);
  private readonly recurring = inject(RecurringService);
  private readonly installments = inject(InstallmentsService);
  private readonly debts = inject(DebtsService);
  readonly attachments = inject(AttachmentsService);

  readonly month = signal(monthOf(todayIso()));
  readonly accountFilter = signal<string>('');
  readonly loadError = signal(false);
  /** true cuando terminó la primera carga (evita mostrar "creá una cuenta" mientras carga). */
  readonly ready = signal(false);
  readonly monthDate = computed(() => fromIsoDate(`${this.month()}-01`));

  private readonly accountById = computed(() => new Map(this.accounts.accounts().map((a) => [a.id, a])));

  /** Movimientos del mes (y de la cuenta elegida), agrupados por día. */
  readonly days = computed(() => {
    const account = this.accountFilter();
    const entries = this.transactions
      .ledger()
      .filter((e) => monthOf(e.date) === this.month())
      .filter((e) => !account || (e.kind === 'single' ? e.tx.accountId === account : e.out.accountId === account || e.in.accountId === account));
    const days: { date: string; entries: LedgerEntry[] }[] = [];
    for (const e of entries) {
      const last = days.at(-1);
      if (last?.date === e.date) last.entries.push(e);
      else days.push({ date: e.date, entries: [e] });
    }
    return days;
  });

  readonly totals = computed(() => {
    const account = this.accountFilter();
    const inMonth = this.transactions
      .transactions()
      .filter((t) => monthOf(t.date) === this.month() && (!account || t.accountId === account));
    return totalsByCurrency(inMonth, (id) => this.accountById().get(id)?.currency ?? '?');
  });

  async ngOnInit() {
    try {
      await Promise.all([this.accounts.load(), this.categories.ensureLoaded(), this.transactions.ensureLoaded(), this.installments.ensureLoaded()]);
      await this.recurring.processDue();
      // Si fallan (p. ej. sin conexión), la lista de movimientos igual sirve.
      await this.attachments.load().catch(() => undefined);
    } catch {
      this.loadError.set(true);
    } finally {
      this.ready.set(true);
    }
  }

  prevMonth() {
    this.month.update((m) => shiftMonth(m, -1));
  }

  nextMonth() {
    this.month.update((m) => shiftMonth(m, 1));
  }

  accountName(id: string) {
    return this.accountById().get(id)?.name ?? '—';
  }

  category(t: Transaction) {
    return t.categoryId ? this.categories.byId().get(t.categoryId) : undefined;
  }

  money(amount: string, accountId: string, sign: '+' | '-' | '' = '') {
    const currency = this.accountById().get(accountId)?.currency ?? 'USD';
    return `${sign}${formatMoney(amount, this.currencies.get(currency))}`;
  }

  moneyIn(amount: string, currency: string) {
    return formatMoney(amount, this.currencies.get(currency));
  }

  isInflow(t: Transaction) {
    return INFLOW_TYPES.has(t.type);
  }

  /** Compras en cuotas, pagos de deudas y préstamos recibidos no se editan: se eliminan y se vuelven a cargar. */
  editable(e: LedgerEntry) {
    return e.kind === 'transfer' || (!e.tx.installmentPlanId && !e.tx.debtId && !e.tx.loanDebtId);
  }

  installmentsOf(planId: string) {
    return this.installments.plans().find((p) => p.id === planId)?.installmentsCount ?? '?';
  }

  openNew() {
    this.dialog.open(TransactionDialog, { autoFocus: 'first-tabbable', injector: this.injector });
  }

  /** En una transferencia, los comprobantes cuelgan de la salida. */
  private main(entry: LedgerEntry) {
    return entry.kind === 'single' ? entry.tx : entry.out;
  }

  attachmentCount(entry: LedgerEntry) {
    return this.attachments.of(this.main(entry).id).length;
  }

  openAttachments(entry: LedgerEntry) {
    const tx = this.main(entry);
    this.dialog.open(AttachmentsDialog, { data: { owner: { transactionId: tx.id }, title: tx.description }, injector: this.injector, maxHeight: '90vh' });
  }

  edit(entry: LedgerEntry) {
    this.dialog.open(TransactionDialog, { data: entry, autoFocus: 'first-tabbable', injector: this.injector });
  }

  async remove(entry: LedgerEntry) {
    const t = (key: string, params?: object) => this.transloco.translate(`transactions.deleteDialog.${key}`, params);
    const tx = this.main(entry);
    const files = this.attachmentCount(entry);
    const message = t(entry.kind === 'transfer' ? 'messageTransfer' : 'message', { description: tx.description });
    const ok = await confirmDialog(this.dialog, {
      title: t('title'),
      message: files ? `${message} ${t('attachments', { n: files })}` : message,
      confirm: t('confirm'),
      cancel: t('cancel'),
      destructive: true,
    });
    if (!ok) return;
    try {
      await this.transactions.remove(tx);
      if (tx.installmentPlanId) this.installments.forgetByTransaction(tx.id);
      if (tx.debtId) await this.debts.load();
      this.snack.open(this.transloco.translate('transactions.deleted'), undefined, { duration: 3000 });
    } catch {
      this.snack.open(this.transloco.translate('transactions.errors.generic'), undefined, { duration: 5000 });
      await this.transactions.load();
    }
  }
}
