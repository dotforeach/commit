import { Component, computed, inject, input, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { MatButtonModule } from '@angular/material/button';
import { MatDialog } from '@angular/material/dialog';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatInputModule } from '@angular/material/input';
import { MatSelectModule } from '@angular/material/select';
import { TranslocoDirective } from '@jsverse/transloco';
import { firstValueFrom } from 'rxjs';
import { CurrenciesService } from '../../core/currencies/currencies.service';
import { compareDecimals, formatMoney, parseDecimalInput } from '../../core/money/decimal';
import { AccountsService } from '../accounts/accounts.service';
import { documentTotals } from '../business/business-math';
import type { BusinessDocument } from '../business/business.model';
import { BusinessService } from '../business/business.service';
import { DocumentDialog } from '../business/document-dialog';
import { CategoriesService } from '../categories/categories.service';
import { AssistantService } from './assistant.service';
import { accountAllows, isDocument, type AiDraft } from './drafts';

/** Propuesta del asistente: se revisa (y corrige) antes de guardar. */
@Component({
  selector: 'app-ai-draft-card',
  imports: [FormsModule, TranslocoDirective, MatButtonModule, MatFormFieldModule, MatInputModule, MatSelectModule],
  styles: `
    :host { display: block; border: 1px solid var(--mat-sys-outline-variant); border-radius: 16px; padding: 14px 16px; margin: 4px 0 12px; }
    h3 { margin: 0 0 6px; font: var(--mat-sys-title-medium); }
    p { margin: 2px 0; overflow-wrap: anywhere; }
    .actions { display: flex; gap: 8px; flex-wrap: wrap; margin-top: 10px; }
    .fields { display: grid; grid-template-columns: repeat(auto-fit, minmax(200px, 1fr)); gap: 0 12px; margin-top: 8px; }
    .error { color: var(--mat-sys-error); }
  `,
  template: `
    <ng-container *transloco="let t; prefix: 'asistente.draft'">
      <h3>{{ t('kind.' + draft().kind) }} · {{ money(draft().amount, draft().currency) }}</h3>
      @if (!editing()) {
        @for (row of rows(); track $index) {
          <p>{{ row.label ? t(row.label) : row.prefix }}: {{ row.value }}</p>
        }
      } @else {
        <div class="fields">
          <mat-form-field><mat-label>{{ t('amount') }}</mat-label><input matInput inputmode="decimal" [(ngModel)]="form.amount" /></mat-form-field>
          @if (draft().kind !== 'debtPayment') {
            <mat-form-field><mat-label>{{ t(draft().kind === 'debt' ? 'name' : 'description') }}</mat-label><input matInput [(ngModel)]="form.description" /></mat-form-field>
          }
          <mat-form-field>
            <mat-label>{{ t(draft().kind === 'debt' ? 'receivedIn' : draft().kind === 'transfer' || draft().kind === 'debtPayment' ? 'from' : 'account') }}</mat-label>
            <mat-select [(ngModel)]="form.accountId">
              @if (draft().kind === 'debt') { <mat-option [value]="null">{{ t('none') }}</mat-option> }
              @for (a of accountOptions(); track a.id) { <mat-option [value]="a.id">{{ a.name }}</mat-option> }
            </mat-select>
          </mat-form-field>
          @if (draft().kind === 'transfer') {
            <mat-form-field>
              <mat-label>{{ t('to') }}</mat-label>
              <mat-select [(ngModel)]="form.toAccountId">
                @for (a of accountOptions(); track a.id) { <mat-option [value]="a.id">{{ a.name }}</mat-option> }
              </mat-select>
            </mat-form-field>
            @if (crossCurrency()) {
              <mat-form-field><mat-label>{{ t('received') }}</mat-label><input matInput inputmode="decimal" [(ngModel)]="form.amountIn" /></mat-form-field>
            }
          }
          @if (draft().kind === 'debtPayment') {
            <mat-form-field><mat-label>{{ t('interest') }}</mat-label><input matInput inputmode="decimal" [(ngModel)]="form.interest" /></mat-form-field>
          }
          @if (draft().kind === 'expense' || draft().kind === 'income') {
            <mat-form-field>
              <mat-label>{{ t('category') }}</mat-label>
              <mat-select [(ngModel)]="form.categoryId">
                <mat-option [value]="null">{{ t('noCategory') }}</mat-option>
                @for (c of categoryOptions(); track c.id) { <mat-option [value]="c.id">{{ c.name }}</mat-option> }
              </mat-select>
            </mat-form-field>
          }
          <mat-form-field><mat-label>{{ t('date') }}</mat-label><input matInput type="date" [(ngModel)]="form.date" /></mat-form-field>
        </div>
        @if (formError()) { <p class="error" role="alert">{{ t('errors.' + formError()) }}</p> }
      }

      @switch (draft().status) {
        @case ('pending') {
          <div class="actions">
            @if (editing()) {
              <button mat-flat-button (click)="apply()">{{ t('apply') }}</button>
              <button mat-button (click)="editing.set(false)">{{ t('cancel') }}</button>
            } @else {
              <button mat-flat-button (click)="assistant.confirm(draft().id)" data-testid="draft-save">{{ t(document() ? 'saveDraft' : 'save') }}</button>
              <button mat-button (click)="edit()">{{ t('edit') }}</button>
              <button mat-button (click)="assistant.discard(draft().id)">{{ t('discard') }}</button>
            }
          </div>
        }
        @case ('saving') { <p>{{ t('saving') }}</p> }
        @case ('saved') { <p data-testid="draft-saved">✓ {{ t('saved') }}</p> }
        @case ('discarded') { <p>{{ t('discarded') }}</p> }
      }
      @if (draft().note) { <p class="error" role="alert">{{ draft().note }}</p> }
    </ng-container>
  `,
})
export class AiDraftCard {
  readonly draft = input.required<AiDraft>();
  readonly assistant = inject(AssistantService);
  private readonly accounts = inject(AccountsService);
  private readonly categories = inject(CategoriesService);
  private readonly currencies = inject(CurrenciesService);
  private readonly business = inject(BusinessService);
  private readonly dialog = inject(MatDialog);

  readonly editing = signal(false);
  readonly formError = signal<string | null>(null);
  readonly document = computed(() => isDocument(this.draft().kind));
  form = { amount: '', description: '', date: '', accountId: null as string | null, toAccountId: null as string | null, categoryId: null as string | null, amountIn: '', interest: '' };

  money = (amount: string, currency: string) => formatMoney(amount, this.currencies.get(currency));
  private account = (id: string | null | undefined) => this.accounts.accounts().find((a) => a.id === id);

  readonly rows = computed((): { label?: string; prefix?: string; value: string }[] => {
    const d = this.draft();
    const from = this.account(d.accountId)?.name ?? '—';
    if (d.doc) {
      return [
        { label: 'client', value: d.doc.clientName },
        { label: 'date', value: d.date },
        ...(d.doc.dueDate ? [{ label: d.kind === 'quote' ? 'validUntil' : 'due', value: d.doc.dueDate }] : []),
        ...d.doc.items.map((i) => ({ prefix: `${i.quantity} × ${this.money(i.unitPrice, d.currency)}`, value: `${i.description}${i.discountPct === '0' ? '' : ` · −${i.discountPct}%`}${i.taxPct === '0' ? '' : ` · +${i.taxPct}%`}` })),
        { label: 'taxes', value: this.money(documentTotals(d.doc.items).tax, d.currency) },
        ...(d.doc.notes ? [{ label: 'notes', value: d.doc.notes }] : []),
        ...(d.doc.terms ? [{ label: 'terms', value: d.doc.terms }] : []),
      ];
    }
    if (d.kind === 'debt') {
      return [{ label: 'name', value: d.description }, { label: 'date', value: d.date }, ...(d.lender ? [{ label: 'lender', value: d.lender }] : []), { label: 'receivedIn', value: this.account(d.accountId)?.name ?? '—' }];
    }
    if (d.kind === 'transfer') {
      const to = this.account(d.toAccountId);
      return [{ label: 'from', value: from }, { label: 'to', value: to?.name ?? '—' }, ...(to && to.currency !== d.currency ? [{ label: 'received', value: this.money(d.amountIn!, to.currency) }] : []), { label: 'description', value: d.description }, { label: 'date', value: d.date }];
    }
    if (d.kind === 'debtPayment') {
      return [{ label: 'debt', value: d.description }, { label: 'from', value: from }, ...(d.interest ? [{ label: d.interestEstimated ? 'interestEstimated' : 'interest', value: this.money(d.interest, d.currency) }] : []), { label: 'date', value: d.date }];
    }
    return [{ label: 'description', value: d.description }, { label: 'date', value: d.date }, { label: 'account', value: from }, { label: 'category', value: this.categories.categories().find((c) => c.id === d.categoryId)?.name ?? '—' }];
  });

  readonly accountOptions = computed(() => {
    const d = this.draft();
    return this.accounts.accounts().filter((a) => {
      if (d.kind === 'transfer') return !a.archived;
      if (d.kind === 'debtPayment') return !a.archived && a.currency === d.currency;
      if (d.kind === 'debt') return accountAllows(a, 'income') && a.currency === d.currency;
      return accountAllows(a, d.kind);
    });
  });
  readonly categoryOptions = computed(() => this.categories.categories().filter((c) => !c.archived && c.kind === (this.draft().kind === 'income' ? 'INCOME' : 'EXPENSE')));

  crossCurrency() {
    const from = this.account(this.form.accountId), to = this.account(this.form.toAccountId);
    return !!from && !!to && from.currency !== to.currency;
  }

  async edit() {
    const d = this.draft();
    if (d.doc) return this.editDocument(d);
    this.form = { amount: d.amount, description: d.description, date: d.date, accountId: d.accountId, toAccountId: d.toAccountId ?? null, categoryId: d.categoryId ?? null, amountIn: d.amountIn ?? '', interest: d.interest ?? '' };
    this.formError.set(null);
    this.editing.set(true);
  }

  /** Los documentos se corrigen en el mismo editor de Negocio; guardar allí cierra la propuesta. */
  private async editDocument(d: AiDraft) {
    const doc = d.doc!;
    await this.business.ensureLoaded();
    const kind = d.kind === 'quote' ? 'QUOTE' : 'INVOICE';
    const empty = { name: '', taxId: '', email: '', phone: '', address: '' };
    const from: BusinessDocument = { id: '', kind, status: 'DRAFT', number: null, issueDate: d.date, dueDate: doc.dueDate, currency: d.currency, clientId: doc.clientId, revision: '0', issuer: empty, client: { ...empty, name: doc.clientName }, items: doc.items, notes: doc.notes, terms: doc.terms, paidAt: null, transactionId: null };
    const saved = await firstValueFrom(this.dialog.open(DocumentDialog, { data: { kind, from, issueDate: d.date, dueDate: doc.dueDate }, maxWidth: '95vw' }).afterClosed());
    if (saved) this.assistant.markSaved(d.id);
  }

  apply() {
    const d = this.draft();
    const f = this.form;
    const amount = parseDecimalInput(f.amount);
    if (!amount || compareDecimals(amount, '0') <= 0) return this.formError.set('amount');
    const payment = d.kind === 'debtPayment';
    if (!payment && !f.description.trim()) return this.formError.set('description');
    if (!f.accountId && d.kind !== 'debt') return this.formError.set('account');
    let amountIn = d.amountIn;
    if (d.kind === 'transfer') {
      if (!f.toAccountId || f.toAccountId === f.accountId) return this.formError.set('destination');
      amountIn = this.crossCurrency() ? parseDecimalInput(f.amountIn) : amount;
      if (!amountIn || compareDecimals(amountIn, '0') <= 0) return this.formError.set('received');
    }
    let interest: string | null = null;
    if (payment && f.interest.trim()) {
      interest = parseDecimalInput(f.interest);
      if (interest === null || compareDecimals(interest, '0') < 0 || compareDecimals(interest, amount) > 0) return this.formError.set('interest');
    }
    if (!f.date) return this.formError.set('date');
    this.assistant.updateDraft({
      ...d,
      amount,
      date: f.date,
      description: payment ? d.description : f.description.trim(),
      currency: d.kind === 'debt' || payment ? d.currency : (this.account(f.accountId)?.currency ?? d.currency),
      accountId: f.accountId,
      toAccountId: f.toAccountId,
      categoryId: f.categoryId,
      amountIn,
      interest,
      interestEstimated: !!d.interestEstimated && interest === d.interest,
    });
    this.editing.set(false);
  }
}
