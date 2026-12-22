import { Component, computed, inject, signal, type OnInit } from '@angular/core';
import { ActivatedRoute, RouterLink } from '@angular/router';
import { MatButtonModule } from '@angular/material/button';
import { MatButtonToggleModule } from '@angular/material/button-toggle';
import { MatIconModule } from '@angular/material/icon';
import { TranslocoDirective } from '@jsverse/transloco';
import { CurrenciesService } from '../../core/currencies/currencies.service';
import { formatMoney } from '../../core/money/decimal';
import { documentTotals, lineTotals, centsToString, taxByRate, isFilledItem } from './business-math';
import { DOC_PALETTES, DOC_PALETTE_NAMES, DOC_TEMPLATES, docNumber, type DocPalette, type DocTemplate } from './business.model';
import { BusinessService } from './business.service';

/** Vista imprimible de un documento (se guarda como PDF desde el diálogo de impresión del navegador). */
@Component({
  selector: 'app-document-view',
  imports: [RouterLink, TranslocoDirective, MatButtonModule, MatButtonToggleModule, MatIconModule],
  styles: `
    .page { max-width: 820px; margin: 0 auto; padding: 24px 16px; }
    .toolbar { display: flex; gap: 8px; margin-bottom: 16px; flex-wrap: wrap; align-items: center; }
    .sheet { background: #fff; color: #1b1b1f; padding: 32px; border-radius: 12px; max-width: 820px; margin: 0 auto; border: 1px solid var(--mat-sys-outline-variant); }
    .top { display: flex; justify-content: space-between; gap: 24px; flex-wrap: wrap; }
    h1 { font-size: 28px; margin: 0 0 4px; }
    .muted { color: #5c5c66; font-size: 13px; white-space: pre-line; }
    table { width: 100%; border-collapse: collapse; margin: 24px 0 8px; font-size: 14px; }
    th { text-align: left; border-bottom: 2px solid #1b1b1f; padding: 6px 4px; }
    td { padding: 6px 4px; border-bottom: 1px solid #e2e2e8; vertical-align: top; }
    .num { text-align: right; white-space: nowrap; }
    .totals { margin-left: auto; width: min(320px, 100%); font-size: 14px; }
    .totals div { display: flex; justify-content: space-between; padding: 3px 0; }
    .totals .grand { border-top: 2px solid #1b1b1f; margin-top: 4px; padding-top: 6px; font-size: 18px; font-weight: 600; }
    .status { display: inline-block; border: 2px solid; padding: 2px 10px; border-radius: 6px; font-weight: 700; letter-spacing: .08em; }
    .legal { margin-top: 28px; font-size: 11px; color: #5c5c66; border-top: 1px solid #e2e2e8; padding-top: 8px; }
    .templates mat-button-toggle-group { flex-wrap: wrap; }
    .templates { display: flex; gap: 8px; align-items: center; flex-wrap: wrap; margin-bottom: 16px; }

    /* El color elegido (--accent) acompaña al negro. */
    h1, .totals .grand { color: var(--accent); }
    th { border-bottom-color: var(--accent); }
    .totals .grand { border-top-color: var(--accent); }
    .swatch { display: inline-block; width: 14px; height: 14px; border-radius: 50%; margin-right: 6px; vertical-align: -2px; border: 1px solid var(--mat-sys-outline); }
    .sheet { print-color-adjust: exact; -webkit-print-color-adjust: exact; }

    /* Moderna: franja del color en el encabezado y tabla con cabecera negra. */
    .sheet.modern .top { background: var(--accent); color: #fff; padding: 20px; border-radius: 8px; }
    .sheet.modern h1 { color: #fff; }
    .sheet.modern .top .muted { color: #e4e4ee; }
    .sheet.modern .top .status { color: #fff !important; }
    .sheet.modern th { background: #1b1b1f; color: #fff; border-bottom: 3px solid var(--accent); padding: 8px 6px; }
    .sheet.modern td { padding: 8px 6px; }

    /* Minimalista: más aire y sin líneas. */
    .sheet.minimal h1 { font-size: 20px; font-weight: 400; }
    .sheet.minimal th { border-bottom: 1px solid #e2e2e8; font-weight: 500; }
    .sheet.minimal td { border-bottom: 0; padding: 10px 4px; }
    .sheet.minimal .totals .grand { border-top: 1px solid #e2e2e8; }
    .sheet.minimal .legal { border-top: 0; }

    @media print {
      :host { display: block; }
      .page { max-width: none; padding: 0; }
      .toolbar, .templates { display: none !important; }
      .sheet { border: 0; padding: 0; max-width: none; border-radius: 0; }
    }
  `,
  template: `
    <ng-container *transloco="let t; prefix: 'negocio'">
      @if (doc(); as d) {
        <section class="page">
          <div class="toolbar">
            <a mat-button routerLink="/negocio"><mat-icon fontSet="material-symbols-outlined">arrow_back</mat-icon>{{ t('back') }}</a>
            <button mat-flat-button (click)="print()" data-testid="doc-print"><mat-icon fontSet="material-symbols-outlined">print</mat-icon>{{ t('print') }}</button>
            <span class="muted">{{ t('printHint') }}</span>
          </div>
          <div class="templates">
            <span>{{ t('issuer.template') }}</span>
            <mat-button-toggle-group [value]="template()" (change)="chosen.set($event.value)" [hideSingleSelectionIndicator]="true" [attr.aria-label]="t('issuer.template')">
              @for (option of templates; track option) {
                <mat-button-toggle [value]="option" [attr.data-testid]="'template-' + option">{{ t('template.' + option) }}</mat-button-toggle>
              }
            </mat-button-toggle-group>
          </div>
          <div class="templates">
            <span>{{ t('issuer.palette') }}</span>
            <mat-button-toggle-group [value]="palette()" (change)="chosenPalette.set($event.value)" [hideSingleSelectionIndicator]="true" [attr.aria-label]="t('issuer.palette')">
              @for (option of palettes; track option) {
                <mat-button-toggle [value]="option" [attr.data-testid]="'palette-' + option"><span class="swatch" [style.background]="colors[option]" aria-hidden="true"></span>{{ t('palette.' + option) }}</mat-button-toggle>
              }
            </mat-button-toggle-group>
          </div>
          <article class="sheet" [class]="template()" [style.--accent]="colors[palette()]" data-testid="doc-sheet">
            <div class="top">
              <div>
                <h1>{{ t('kind.' + d.kind) }} {{ number() }}</h1>
                @if (d.status === 'VOID') { <span class="status" style="color:#b3261e">{{ t('status.VOID') }}</span> }
                @else if (d.status === 'PAID') { <span class="status" style="color:#1a7f4b">{{ t('status.PAID') }}</span> }
                @else if (d.status === 'DRAFT') { <span class="status" style="color:#5c5c66">{{ t('status.DRAFT') }}</span> }
                <div class="muted" style="margin-top: 8px">{{ t('doc.issueDate') }}: {{ d.issueDate }}@if (d.dueDate) { · {{ d.kind === 'QUOTE' ? t('doc.validUntil') : t('doc.dueDate') }}: {{ d.dueDate }} }</div>
              </div>
              <div style="text-align: right">
                <strong>{{ d.issuer.name }}</strong>
                <div class="muted">@if (d.issuer.taxId) { {{ t('party.taxId') }}: {{ d.issuer.taxId }}{{ '\\n' }} }{{ d.issuer.address }}{{ '\\n' }}{{ d.issuer.phone }} {{ d.issuer.email }}</div>
              </div>
            </div>
            <div style="margin-top: 20px">
              <div class="muted">{{ t('doc.billTo') }}</div>
              <strong>{{ d.client.name }}</strong>
              <div class="muted">@if (d.client.taxId) { {{ t('party.taxId') }}: {{ d.client.taxId }}{{ '\\n' }} }{{ d.client.address }}{{ '\\n' }}{{ d.client.phone }} {{ d.client.email }}</div>
            </div>
            <table>
              <thead><tr><th>{{ t('item.description') }}</th><th class="num">{{ t('item.quantity') }}</th><th class="num">{{ t('item.unitPrice') }}</th><th class="num">{{ t('item.discount') }}</th><th class="num">{{ t('item.tax') }}</th><th class="num">{{ t('doc.total') }}</th></tr></thead>
              <tbody>
                @for (it of items(); track $index) {
                  <tr>
                    <td>{{ it.description }}</td>
                    <td class="num">{{ it.quantity }}</td>
                    <td class="num">{{ money(it.unitPrice) }}</td>
                    <td class="num">{{ it.discountPct }}%</td>
                    <td class="num">{{ it.taxPct }}%</td>
                    <td class="num">{{ line(it) }}</td>
                  </tr>
                }
              </tbody>
            </table>
            <div class="totals">
              <div><span>{{ t('doc.subtotal') }}</span><span>{{ money(totals().subtotal) }}</span></div>
              @if (totals().discount !== '0.00') { <div><span>{{ t('doc.discount') }}</span><span>-{{ money(totals().discount) }}</span></div> }
              @for (r of rates(); track r.rate) { <div><span>{{ t('doc.taxAt', { rate: r.rate }) }}</span><span>{{ money(r.amount) }}</span></div> }
              <div class="grand"><span>{{ t('doc.total') }}</span><span>{{ money(totals().total) }}</span></div>
            </div>
            @if (d.notes) { <p style="margin-top: 20px; white-space: pre-line">{{ d.notes }}</p> }
            @if (d.terms) { <p class="muted" style="margin-top: 12px">{{ d.terms }}</p> }
            <p class="legal">{{ t('legal') }}</p>
          </article>
        </section>
      } @else {
        <section class="page"><a mat-button routerLink="/negocio">{{ t('back') }}</a><p>{{ t('notFound') }}</p></section>
      }
    </ng-container>
  `,
})
export class DocumentView implements OnInit {
  private readonly business = inject(BusinessService);
  private readonly currencies = inject(CurrenciesService);
  private readonly id = inject(ActivatedRoute).snapshot.paramMap.get('id');
  private readonly ready = signal(false);

  readonly doc = computed(() => (this.ready() ? (this.business.documents().find((d) => d.id === this.id) ?? null) : null));
  readonly items = computed(() => this.doc()?.items.filter(isFilledItem) ?? []);
  readonly totals = computed(() => documentTotals(this.items()));
  readonly rates = computed(() => taxByRate(this.items()));
  readonly number = computed(() => docNumber(this.doc()?.number ?? null));

  readonly templates = DOC_TEMPLATES;
  /** Cambio solo para esta vista; la de siempre se guarda en "Mi negocio". */
  readonly chosen = signal<DocTemplate | null>(null);
  readonly template = computed(() => this.chosen() ?? this.business.issuer()?.template ?? 'classic');

  readonly palettes = DOC_PALETTE_NAMES;
  readonly colors = DOC_PALETTES;
  readonly chosenPalette = signal<DocPalette | null>(null);
  readonly palette = computed(() => this.chosenPalette() ?? this.business.issuer()?.palette ?? 'black');

  async ngOnInit() {
    await this.business.ensureLoaded();
    this.ready.set(true);
  }

  money = (amount: string) => formatMoney(amount, this.currencies.get(this.doc()?.currency ?? 'USD'));
  line = (it: Parameters<typeof lineTotals>[0]) => this.money(centsToString(lineTotals(it).total));
  print() {
    window.print();
  }
}
