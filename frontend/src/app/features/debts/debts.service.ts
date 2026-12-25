import { HttpClient } from '@angular/common/http';
import { OfflineCacheService } from '../../core/offline/offline-cache.service';
import { Injectable, effect, inject, signal, untracked } from '@angular/core';
import { firstValueFrom } from 'rxjs';
import { v7 as uuidv7 } from 'uuid';
import { KeyVaultService } from '../../core/crypto/key-vault.service';
import { HouseholdContextService } from '../../core/households/household-context.service';
import type { TransactionPayload } from '../transactions/transaction.model';
import { TransactionsService } from '../transactions/transactions.service';
import { outstandingBalance } from './debt-math';
import type { RequestBody } from '../../core/api/api-contract';
import type { BreakdownDraft, Debt, DebtDraft, DebtDto, DebtPayload, DebtPayment, PaymentDraft, PaymentPayload } from './debt.model';

@Injectable({ providedIn: 'root' })
export class DebtsService {
  private readonly offlineCache = inject(OfflineCacheService);
  private readonly http = inject(HttpClient);
  private readonly household = inject(HouseholdContextService);
  private readonly transactions = inject(TransactionsService);
  private readonly state = signal<Debt[]>([]);
  private loaded = false;

  readonly debts = this.state.asReadonly();

  constructor() {
    const vault = inject(KeyVaultService);
    effect(() => {
      // Al bloquear o cambiar de hogar, los datos descifrados no quedan en memoria.
      vault.generation();
      untracked(() => {
        this.state.set([]);
        this.loaded = false;
      });
    });
  }

  private base() {
    return `/api/households/${this.household.requireHousehold().id}/debts`;
  }

  balance(d: Debt): string {
    return outstandingBalance(d.originalAmount, d.payments);
  }

  async ensureLoaded() {
    if (this.loaded) return;
    await this.load();
  }

  async load() {
    const { items } = await this.offlineCache.cached(this.base(), () => firstValueFrom(this.http.get<{ items: DebtDto[] }>(this.base())));
    this.state.set(await Promise.all(items.map((dto) => this.decrypt(dto))));
    this.loaded = true;
  }

  /**
   * Crea la deuda. Con `received`, además suma el monto a esa cuenta como dinero prestado (no es un
   * ingreso); si eso falla, la deuda no queda a medias.
   */
  async create(draft: DebtDraft, received?: { accountId: string; description: string }) {
    const id = uuidv7();
    const debt = await this.decrypt(await firstValueFrom(this.http.post<DebtDto>(this.base(), { id, ...(await this.encrypt(id, draft)) })));
    this.upsert(debt);
    if (!received) return id;
    try {
      await this.transactions.createSingle({
        type: 'ADJUSTMENT_IN',
        accountId: received.accountId,
        categoryId: null,
        date: draft.startDate,
        amount: draft.originalAmount,
        description: received.description,
        notes: null,
        loanDebtId: id,
      });
    } catch (error) {
      await this.remove(debt);
      throw error;
    }
    await this.transactions.load();
    return id;
  }

  async update(debt: Debt, draft: DebtDraft) {
    const body = { expectedRevision: debt.revision, ...(await this.encrypt(debt.id, draft)) };
    this.upsert(await this.decrypt(await firstValueFrom(this.http.put<DebtDto>(`${this.base()}/${debt.id}`, body))));
  }

  async remove(debt: Debt) {
    await firstValueFrom(this.http.delete(`${this.base()}/${debt.id}`, { params: { expectedRevision: debt.revision } }));
    this.state.update((l) => l.filter((d) => d.id !== debt.id));
  }

  /** Registra el pago (gasto en la cuenta + pago de la deuda) y recarga los movimientos. */
  async addPayment(debt: Debt, p: PaymentDraft) {
    const id = uuidv7();
    const txId = uuidv7();
    const { date: _d, accountId: _a, categoryId: _c, description: _t, ...amounts } = p;
    const paymentPayload: PaymentPayload = { ...amounts, feesPart: null };
    const txPayload: TransactionPayload = { amount: p.amount, description: p.description, notes: null };
    const body = {
      id,
      date: p.date,
      ...(await this.household.seal('debt_payments', id, paymentPayload)),
      transaction: { id: txId, accountId: p.accountId, categoryId: p.categoryId, ...(await this.household.seal('transactions', txId, txPayload)) },
    } satisfies RequestBody<'/api/households/{householdId}/debts/{id}/payments', 'post'>;
    this.upsert(await this.decrypt(await firstValueFrom(this.http.post<DebtDto>(`${this.base()}/${debt.id}/payments`, body))));
    await this.transactions.load();
    return txId;
  }

  /** Corrige en qué se fue un pago; el monto y el movimiento no cambian. */
  async updateBreakdown(debt: Debt, payment: DebtPayment, breakdown: BreakdownDraft) {
    const payload: PaymentPayload = { amount: payment.amount, feesPart: payment.feesPart, ...breakdown };
    const body = {
      expectedRevision: payment.revision,
      ...(await this.household.seal('debt_payments', payment.id, payload)),
    } satisfies RequestBody<'/api/households/{householdId}/debts/{id}/payments/{paymentId}', 'put'>;
    this.upsert(await this.decrypt(await firstValueFrom(this.http.put<DebtDto>(`${this.base()}/${debt.id}/payments/${payment.id}`, body))));
  }

  /** Marca como saldada la deuda sin saldo y reactiva la saldada que volvió a tenerlo. */
  async syncStatus(debtId: string): Promise<'PAID_OFF' | 'ACTIVE' | null> {
    const debt = this.state().find((d) => d.id === debtId);
    if (!debt) return null;
    const settled = Number(this.balance(debt)) <= 0.005;
    const status = debt.status === 'ACTIVE' && settled ? 'PAID_OFF' : debt.status === 'PAID_OFF' && !settled ? 'ACTIVE' : null;
    if (!status) return null;
    const { id: _i, revision: _r, payments: _p, ...draft } = debt;
    await this.update(debt, { ...draft, status });
    return status;
  }

  async removePayment(debt: Debt, paymentId: string) {
    this.upsert(await this.decrypt(await firstValueFrom(this.http.delete<DebtDto>(`${this.base()}/${debt.id}/payments/${paymentId}`))));
    await this.transactions.load();
  }

  private upsert(d: Debt) {
    this.state.update((l) => [...l.filter((x) => x.id !== d.id), d]);
  }

  private async encrypt(id: string, d: DebtDraft) {
    const payload: DebtPayload = {
      name: d.name,
      lender: d.lender,
      originalAmount: d.originalAmount,
      annualRate: d.annualRate,
      indexName: d.indexName,
      minimumPayment: d.minimumPayment,
      critical: d.critical ?? null,
    };
    return {
      accountId: d.accountId,
      kind: d.kind,
      currency: d.currency,
      rateType: d.rateType,
      amortization: d.amortization,
      termMonths: d.termMonths,
      startDate: d.startDate,
      paymentDay: d.paymentDay,
      status: d.status,
      ...(await this.household.seal('debts', id, payload)),
    };
  }

  private async decrypt(dto: DebtDto): Promise<Debt> {
    const p = await this.household.open<DebtPayload>('debts', dto.id, dto.payload, dto.keyVersion);
    const payments = await Promise.all(
      dto.payments.map(async (x) => ({
        id: x.id,
        transactionId: x.transactionId,
        date: x.date,
        revision: x.revision,
        ...(await this.household.open<PaymentPayload>('debt_payments', x.id, x.payload, x.keyVersion)),
      })),
    );
    const { payload: _p, keyVersion: _k, payments: _pp, ...meta } = dto;
    return { ...meta, ...p, payments };
  }
}
