import { HttpErrorResponse } from '@angular/common/http';
import { Component, computed, inject, signal, type OnInit } from '@angular/core';
import { MatButtonModule } from '@angular/material/button';
import { MatButtonToggleModule } from '@angular/material/button-toggle';
import { MatCardModule } from '@angular/material/card';
import { MatDialog } from '@angular/material/dialog';
import { MatIconModule } from '@angular/material/icon';
import { MatMenuModule } from '@angular/material/menu';
import { MatProgressBarModule } from '@angular/material/progress-bar';
import { MatSnackBar } from '@angular/material/snack-bar';
import { RouterLink } from '@angular/router';
import { TranslocoDirective, TranslocoService } from '@jsverse/transloco';
import { CurrenciesService } from '../../core/currencies/currencies.service';
import { HouseholdContextService } from '../../core/households/household-context.service';
import { formatMoney } from '../../core/money/decimal';
import { confirmDialog } from '../../shared/confirm-dialog/confirm-dialog';
import { documentTotals } from './business-math';
import { docNumber, type BusinessDocument, type Client, type DocKind, type DocStatus } from './business.model';
import { BusinessService } from './business.service';
import { DocumentDialog } from './document-dialog';
import { PartyDialog } from './party-dialog';
import { PayDialog } from './pay-dialog';

type Tab = 'documents' | 'clients' | 'me';

/** Negocio: documentos comerciales (no fiscales) para quien emprende. */
@Component({
  selector: 'app-business-page',
  imports: [RouterLink, TranslocoDirective, MatButtonModule, MatButtonToggleModule, MatCardModule, MatIconModule, MatMenuModule, MatProgressBarModule],
  styles: `
    .page { max-width: 820px; margin: 0 auto; padding: 24px 16px; }
    .head { display: flex; gap: 12px; align-items: flex-start; flex-wrap: wrap; justify-content: space-between; }
    .row { display: flex; gap: 12px; align-items: center; padding: 12px 0; border-bottom: 1px solid var(--mat-sys-outline-variant); flex-wrap: wrap; }
    .row .grow { flex: 1 1 220px; min-width: 0; }
    .row .amount { font: var(--mat-sys-title-medium); white-space: nowrap; }
    .meta { color: var(--mat-sys-on-surface-variant); font: var(--mat-sys-body-small); }
    .chip { display: inline-block; padding: 2px 10px; border-radius: 8px; font: var(--mat-sys-label-medium); background: var(--mat-sys-surface-container-high); }
    .chip.PAID, .chip.ACCEPTED { background: var(--mat-sys-primary-container); color: var(--mat-sys-on-primary-container); }
    .chip.VOID, .chip.REJECTED { background: var(--mat-sys-error-container); color: var(--mat-sys-on-error-container); }
    .kpis { display: grid; grid-template-columns: repeat(auto-fit, minmax(170px, 1fr)); gap: 12px; margin: 16px 0; }
    .kpi { padding: 12px 16px; border: 1px solid var(--mat-sys-outline-variant); border-radius: 16px; }
    .kpi strong { display: block; font: var(--mat-sys-title-large); }
    .notice { padding: 12px 16px; border-radius: 12px; background: var(--mat-sys-tertiary-container); color: var(--mat-sys-on-tertiary-container); margin: 12px 0; }
    mat-button-toggle-group { margin: 8px 0; }
  `,
  template: `
    <ng-container *transloco="let t; prefix: 'negocio'">
      <section class="page">
        <header class="head">
          <div>
            <h2>{{ t('title') }}</h2>
            <p class="subtitle">{{ t('subtitle') }}</p>
          </div>
        </header>

        @if (!business.loaded()) {
          <mat-progress-bar mode="indeterminate" />
        }
        @if (loadError()) {
          <p class="error" role="alert">{{ t('errors.load') }}</p>
        }

        @if (business.loaded() && !business.enabled()) {
          <mat-card appearance="outlined" data-testid="business-activate">
            <mat-card-header><mat-card-title>{{ t('activate.title') }}</mat-card-title></mat-card-header>
            <mat-card-content>
              <p>{{ t('activate.body') }}</p>
              @if (!business.entitled()) { <p class="notice">{{ t('activate.plan') }}</p> }
              <p class="meta">{{ t('notFiscal') }}</p>
            </mat-card-content>
            <mat-card-actions>
              <button mat-flat-button [disabled]="!canWrite()" (click)="editIssuer()" data-testid="business-activate-btn">{{ t('activate.cta') }}</button>
            </mat-card-actions>
          </mat-card>
        }

        @if (business.enabled()) {
          @if (!business.entitled()) { <p class="notice" data-testid="business-readonly">{{ t('readonly') }}</p> }
          <p class="meta">{{ t('notFiscal') }}</p>
          <mat-button-toggle-group [value]="tab()" (change)="tab.set($event.value)" [hideSingleSelectionIndicator]="true" aria-label="">
            <mat-button-toggle value="documents" data-testid="tab-documents">{{ t('tabs.documents') }}</mat-button-toggle>
            <mat-button-toggle value="clients" data-testid="tab-clients">{{ t('tabs.clients') }}</mat-button-toggle>
            <mat-button-toggle value="me" data-testid="tab-me">{{ t('tabs.me') }}</mat-button-toggle>
          </mat-button-toggle-group>

          @switch (tab()) {
            @case ('documents') {
              <div class="kpis">
                <div class="kpi"><span class="meta">{{ t('kpi.pending') }}</span><strong data-testid="kpi-pending">{{ summary().pending }}</strong></div>
                <div class="kpi"><span class="meta">{{ t('kpi.paidMonth') }}</span><strong>{{ summary().paidMonth }}</strong></div>
                <div class="kpi"><span class="meta">{{ t('kpi.quotesOpen') }}</span><strong>{{ summary().quotesOpen }}</strong></div>
              </div>
              @if (canWrite() && business.entitled()) {
                <div style="display: flex; gap: 8px; flex-wrap: wrap">
                  <button mat-flat-button (click)="newDoc('INVOICE')" data-testid="new-invoice"><mat-icon fontSet="material-symbols-outlined">receipt_long</mat-icon>{{ t('new.INVOICE') }}</button>
                  <button mat-stroked-button (click)="newDoc('QUOTE')" data-testid="new-quote"><mat-icon fontSet="material-symbols-outlined">request_quote</mat-icon>{{ t('new.QUOTE') }}</button>
                </div>
              }
              @for (d of sortedDocs(); track d.id) {
                <div class="row" [attr.data-testid]="'doc-' + d.id">
                  <div class="grow">
                    <strong>{{ t('kind.' + d.kind) }} {{ num(d) }}</strong>
                    <span class="chip" [class]="d.status" style="margin-left: 8px">{{ t('status.' + d.status) }}</span>
                    <div class="meta">{{ d.client.name }} · {{ d.issueDate }}@if (d.dueDate && d.status === 'SENT') { · {{ d.kind === 'QUOTE' ? t('doc.validUntil') : t('doc.dueDate') }} {{ d.dueDate }} }</div>
                  </div>
                  <span class="amount">{{ total(d) }}</span>
                  <button mat-icon-button [matMenuTriggerFor]="menu" [attr.aria-label]="t('actions')" [attr.data-testid]="'doc-menu-' + d.id"><mat-icon fontSet="material-symbols-outlined">more_vert</mat-icon></button>
                  <mat-menu #menu="matMenu">
                    <a mat-menu-item [routerLink]="['/negocio', d.id]"><mat-icon fontSet="material-symbols-outlined">print</mat-icon>{{ t('act.view') }}</a>
                    @if (canWrite() && business.entitled()) {
                      @if (d.status === 'DRAFT') {
                        <button mat-menu-item (click)="editDoc(d)"><mat-icon fontSet="material-symbols-outlined">edit</mat-icon>{{ t('act.edit') }}</button>
                        <button mat-menu-item (click)="issue(d)" data-testid="act-issue"><mat-icon fontSet="material-symbols-outlined">task_alt</mat-icon>{{ t('act.issue') }}</button>
                        <button mat-menu-item (click)="removeDraft(d)"><mat-icon fontSet="material-symbols-outlined">delete</mat-icon>{{ t('act.delete') }}</button>
                      }
                      @if (d.kind === 'QUOTE' && d.status === 'SENT') {
                        <button mat-menu-item (click)="move(d, 'ACCEPTED')" data-testid="act-accept">{{ t('act.accept') }}</button>
                        <button mat-menu-item (click)="move(d, 'REJECTED')">{{ t('act.reject') }}</button>
                      }
                      @if (d.kind === 'QUOTE' && d.status === 'ACCEPTED') {
                        <button mat-menu-item (click)="toInvoice(d)" data-testid="act-to-invoice"><mat-icon fontSet="material-symbols-outlined">receipt_long</mat-icon>{{ t('act.toInvoice') }}</button>
                      }
                      @if (d.kind === 'INVOICE' && d.status === 'SENT') {
                        <button mat-menu-item (click)="pay(d)" data-testid="act-pay"><mat-icon fontSet="material-symbols-outlined">payments</mat-icon>{{ t('act.pay') }}</button>
                      }
                      @if (d.kind === 'INVOICE' && d.status === 'PAID') {
                        <button mat-menu-item (click)="move(d, 'SENT')">{{ t('act.unpay') }}</button>
                      }
                      @if (d.status === 'SENT' || d.status === 'ACCEPTED' || d.status === 'REJECTED') {
                        <button mat-menu-item (click)="voidDoc(d)">{{ t('act.void') }}</button>
                      }
                    }
                  </mat-menu>
                </div>
              } @empty {
                <p class="meta" style="margin-top: 16px">{{ t('docs.empty') }}</p>
              }
            }
            @case ('clients') {
              @if (canWrite() && business.entitled()) {
                <button mat-flat-button (click)="editClient(null)" data-testid="new-client"><mat-icon fontSet="material-symbols-outlined">add</mat-icon>{{ t('client.new') }}</button>
              }
              @for (c of business.clients(); track c.id) {
                <div class="row" [attr.data-testid]="'client-' + c.id">
                  <div class="grow"><strong>{{ c.name }}</strong><div class="meta">{{ c.taxId }} {{ c.email }} {{ c.phone }}</div></div>
                  @if (canWrite() && business.entitled()) {
                    <button mat-icon-button [attr.aria-label]="t('act.edit')" (click)="editClient(c)"><mat-icon fontSet="material-symbols-outlined">edit</mat-icon></button>
                    <button mat-icon-button [attr.aria-label]="t('act.delete')" (click)="removeClient(c)"><mat-icon fontSet="material-symbols-outlined">delete</mat-icon></button>
                  }
                </div>
              } @empty {
                <p class="meta" style="margin-top: 16px">{{ t('client.empty') }}</p>
              }
            }
            @case ('me') {
              @if (business.issuer(); as me) {
                <mat-card appearance="outlined">
                  <mat-card-header><mat-card-title>{{ me.name }}</mat-card-title><mat-card-subtitle>{{ me.taxId }}</mat-card-subtitle></mat-card-header>
                  <mat-card-content>
                    <p class="meta" style="white-space: pre-line">{{ me.address }}{{ '\\n' }}{{ me.phone }} {{ me.email }}</p>
                    <p>{{ t('issuer.defaultTax') }}: {{ me.defaultTaxPct }} %</p>
                    @if (me.defaultTerms) { <p class="meta" style="white-space: pre-line">{{ me.defaultTerms }}</p> }
                  </mat-card-content>
                  @if (canWrite() && business.entitled()) {
                    <mat-card-actions><button mat-stroked-button (click)="editIssuer()">{{ t('act.edit') }}</button></mat-card-actions>
                  }
                </mat-card>
                <p class="meta" style="margin-top: 12px">{{ t('privacy') }}</p>
              }
            }
          }
        }
      </section>
    </ng-container>
  `,
})
export class BusinessPage implements OnInit {
  readonly business = inject(BusinessService);
  private readonly dialog = inject(MatDialog);
  private readonly snack = inject(MatSnackBar);
  private readonly transloco = inject(TranslocoService);
  private readonly currencies = inject(CurrenciesService);
  private readonly household = inject(HouseholdContextService);

  readonly tab = signal<Tab>('documents');
  readonly loadError = signal(false);
  readonly canWrite = this.household.canWrite;

  /** Más reciente primero: por fecha y, a igual fecha, el creado después. */
  readonly sortedDocs = computed(() =>
    this.business
      .documents()
      .map((d, i) => ({ d, i }))
      .sort((a, b) => b.d.issueDate.localeCompare(a.d.issueDate) || b.i - a.i)
      .map((x) => x.d),
  );

  /** Por cobrar y cobrado del mes, por moneda (no se mezclan monedas). */
  readonly summary = computed(() => {
    const month = new Date().toISOString().slice(0, 7);
    const sum = (docs: BusinessDocument[]) => {
      const byCur = new Map<string, number>();
      for (const d of docs) byCur.set(d.currency, (byCur.get(d.currency) ?? 0) + Number(documentTotals(d.items).total));
      return [...byCur].map(([c, v]) => formatMoney(v.toFixed(2), this.currencies.get(c))).join(' · ') || '—';
    };
    const docs = this.business.documents();
    return {
      pending: sum(docs.filter((d) => d.kind === 'INVOICE' && d.status === 'SENT')),
      paidMonth: sum(docs.filter((d) => d.kind === 'INVOICE' && d.status === 'PAID' && (d.paidAt ?? d.issueDate).startsWith(month))),
      quotesOpen: String(docs.filter((d) => d.kind === 'QUOTE' && d.status === 'SENT').length),
    };
  });

  async ngOnInit() {
    try {
      await this.business.load();
    } catch {
      this.loadError.set(true);
    }
  }

  num = (d: BusinessDocument) => (d.number === null ? '' : docNumber(d.number));
  total = (d: BusinessDocument) => formatMoney(documentTotals(d.items).total, this.currencies.get(d.currency));

  editIssuer() {
    this.dialog.open(PartyDialog, { data: { mode: 'issuer' }, autoFocus: 'first-tabbable' });
  }
  editClient(c: Client | null) {
    this.dialog.open(PartyDialog, { data: { mode: 'client', client: c }, autoFocus: 'first-tabbable' });
  }
  async removeClient(c: Client) {
    if (!(await confirmDialog(this.dialog, { title: this.tr('client.deleteTitle'), message: this.tr('client.deleteBody'), confirm: this.tr('act.delete'), cancel: this.tr('cancel'), destructive: true }))) return;
    await this.run(() => this.business.removeClient(c));
  }
  newDoc(kind: DocKind) {
    this.dialog.open(DocumentDialog, { data: { kind }, maxWidth: '95vw' });
  }
  editDoc(d: BusinessDocument) {
    this.dialog.open(DocumentDialog, { data: { kind: d.kind, doc: d }, maxWidth: '95vw' });
  }
  toInvoice(q: BusinessDocument) {
    this.dialog.open(DocumentDialog, { data: { kind: 'INVOICE', from: q }, maxWidth: '95vw' });
  }
  pay(d: BusinessDocument) {
    this.dialog.open(PayDialog, { data: d });
  }
  async issue(d: BusinessDocument) {
    if (!(await confirmDialog(this.dialog, { title: this.tr('issue.title'), message: this.tr('issue.body'), confirm: this.tr('act.issue'), cancel: this.tr('cancel') }))) return;
    await this.run(() => this.business.setStatus(d, 'SENT'));
  }
  async voidDoc(d: BusinessDocument) {
    if (!(await confirmDialog(this.dialog, { title: this.tr('void.title'), message: this.tr('void.body'), confirm: this.tr('act.void'), cancel: this.tr('cancel'), destructive: true }))) return;
    await this.run(() => this.business.setStatus(d, 'VOID'));
  }
  async removeDraft(d: BusinessDocument) {
    if (!(await confirmDialog(this.dialog, { title: this.tr('docs.deleteTitle'), message: this.tr('docs.deleteBody'), confirm: this.tr('act.delete'), cancel: this.tr('cancel'), destructive: true }))) return;
    await this.run(() => this.business.removeDraft(d));
  }
  async move(d: BusinessDocument, status: Exclude<DocStatus, 'DRAFT'>) {
    await this.run(() => this.business.setStatus(d, status));
  }

  private tr(key: string) {
    return this.transloco.translate('negocio.' + key);
  }

  private async run(action: () => Promise<unknown>) {
    try {
      await action();
    } catch (e) {
      const key = e instanceof HttpErrorResponse && e.status === 403 ? 'errors.plan' : e instanceof HttpErrorResponse && e.status === 409 ? 'errors.conflict' : 'errors.generic';
      this.snack.open(this.tr(key), undefined, { duration: 4000 });
    }
  }
}
