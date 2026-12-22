import { HttpErrorResponse } from '@angular/common/http';
import { Component, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { MatButtonModule } from '@angular/material/button';
import { MAT_DIALOG_DATA, MatDialogModule, MatDialogRef } from '@angular/material/dialog';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatInputModule } from '@angular/material/input';
import { MatSelectModule } from '@angular/material/select';
import { TranslocoDirective } from '@jsverse/transloco';
import { BusinessService } from './business.service';
import { DOC_PALETTE_NAMES, DOC_TEMPLATES, emptyParty, type Client, type IssuerPayload } from './business.model';

export interface PartyDialogData {
  mode: 'client' | 'issuer';
  client?: Client | null;
}

/** Alta y edición de un cliente, o del perfil del propio negocio. */
@Component({
  selector: 'app-party-dialog',
  imports: [FormsModule, TranslocoDirective, MatButtonModule, MatDialogModule, MatFormFieldModule, MatInputModule, MatSelectModule],
  styleUrl: '../transactions/transaction-dialog/transaction-dialog.scss',
  template: `
    <ng-container *transloco="let t; prefix: 'negocio'">
      <h2 mat-dialog-title>{{ data.mode === 'issuer' ? t('issuer.title') : data.client ? t('client.edit') : t('client.new') }}</h2>
      <mat-dialog-content>
        <div class="fields">
          <mat-form-field><mat-label>{{ t('party.name') }}</mat-label><input matInput maxlength="120" [(ngModel)]="v.name" data-testid="party-name" /></mat-form-field>
          <mat-form-field><mat-label>{{ t('party.taxId') }}</mat-label><input matInput maxlength="40" [(ngModel)]="v.taxId" /></mat-form-field>
          <div class="row">
            <mat-form-field><mat-label>{{ t('party.email') }}</mat-label><input matInput type="email" maxlength="120" [(ngModel)]="v.email" /></mat-form-field>
            <mat-form-field><mat-label>{{ t('party.phone') }}</mat-label><input matInput maxlength="40" [(ngModel)]="v.phone" /></mat-form-field>
          </div>
          <mat-form-field><mat-label>{{ t('party.address') }}</mat-label><textarea matInput rows="2" maxlength="300" [(ngModel)]="v.address"></textarea></mat-form-field>
          @if (data.mode === 'issuer') {
            <mat-form-field><mat-label>{{ t('issuer.defaultTax') }}</mat-label><input matInput inputmode="decimal" [(ngModel)]="tax" /><span matTextSuffix>%</span><mat-hint>{{ t('issuer.defaultTaxHint') }}</mat-hint></mat-form-field>
            <mat-form-field><mat-label>{{ t('issuer.terms') }}</mat-label><textarea matInput rows="3" maxlength="1000" [(ngModel)]="terms"></textarea><mat-hint>{{ t('issuer.termsHint') }}</mat-hint></mat-form-field>
            <mat-form-field>
              <mat-label>{{ t('issuer.template') }}</mat-label>
              <mat-select [(ngModel)]="template" data-testid="issuer-template">
                @for (option of templates; track option) { <mat-option [value]="option">{{ t('template.' + option) }}</mat-option> }
              </mat-select>
            </mat-form-field>
            <mat-form-field>
              <mat-label>{{ t('issuer.palette') }}</mat-label>
              <mat-select [(ngModel)]="colorScheme" data-testid="issuer-palette">
                @for (option of palettes; track option) { <mat-option [value]="option">{{ t('palette.' + option) }}</mat-option> }
              </mat-select>
            </mat-form-field>
          } @else {
            <mat-form-field><mat-label>{{ t('party.notes') }}</mat-label><textarea matInput rows="2" maxlength="500" [(ngModel)]="v.notes"></textarea></mat-form-field>
          }
        </div>
        @if (error()) {
          <p class="error" role="alert">{{ t(error()!) }}</p>
        }
      </mat-dialog-content>
      <mat-dialog-actions align="end">
        <button mat-button mat-dialog-close>{{ t('cancel') }}</button>
        <button mat-flat-button [disabled]="!v.name.trim() || busy()" (click)="save()" data-testid="party-save">{{ t('save') }}</button>
      </mat-dialog-actions>
    </ng-container>
  `,
})
export class PartyDialog {
  readonly data = inject<PartyDialogData>(MAT_DIALOG_DATA);
  private readonly ref = inject(MatDialogRef<PartyDialog, boolean>);
  private readonly business = inject(BusinessService);

  readonly busy = signal(false);
  readonly error = signal<string | null>(null);
  v = { ...emptyParty(), ...(this.data.mode === 'issuer' ? (this.business.issuer() ?? {}) : (this.data.client ?? {})) };
  tax = this.business.issuer()?.defaultTaxPct ?? '7';
  terms = this.business.issuer()?.defaultTerms ?? '';

  template = this.business.issuer()?.template ?? 'classic';
  readonly templates = DOC_TEMPLATES;
  colorScheme = this.business.issuer()?.palette ?? 'black';
  readonly palettes = DOC_PALETTE_NAMES;

  async save() {
    this.busy.set(true);
    this.error.set(null);
    const base = { name: this.v.name.trim(), taxId: this.v.taxId.trim(), email: this.v.email.trim(), phone: this.v.phone.trim(), address: this.v.address.trim(), notes: this.v.notes ?? '' };
    try {
      if (this.data.mode === 'issuer') await this.business.saveIssuer({ ...base, defaultTaxPct: this.tax.trim() || '0', defaultTerms: this.terms.trim(), template: this.template, palette: this.colorScheme } satisfies IssuerPayload);
      else await this.business.saveClient(this.data.client ?? null, base);
      this.ref.close(true);
    } catch (e) {
      this.error.set(e instanceof HttpErrorResponse && e.status === 403 ? 'errors.plan' : e instanceof HttpErrorResponse && e.status === 409 ? 'errors.conflict' : 'errors.generic');
    } finally {
      this.busy.set(false);
    }
  }
}
