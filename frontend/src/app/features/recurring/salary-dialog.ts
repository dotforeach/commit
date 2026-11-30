import { Component, inject, signal } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { MatButtonModule } from '@angular/material/button';
import { MAT_DIALOG_DATA, MatDialogModule, MatDialogRef } from '@angular/material/dialog';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatSelectModule } from '@angular/material/select';
import { TranslocoDirective } from '@jsverse/transloco';
import type { PaySchedule } from './salary-schedule';
import { SalarySetup, type SalarySetupValue } from './salary-setup';

export interface SalaryDialogData {
  accounts: { id: string; name: string }[];
  accountId: string | null;
  monthlyNet: string | null;
  schedule: PaySchedule | null;
  currency: { code: string; symbol: string; decimals: number };
}
export interface SalaryDialogResult {
  accountId: string;
  value: SalarySetupValue;
}

/** Configurar el sueldo desde Recurrentes: mensual o quincenal, neto o con descuentos de ley. */
@Component({
  selector: 'app-salary-dialog',
  imports: [FormsModule, TranslocoDirective, MatButtonModule, MatDialogModule, MatFormFieldModule, MatSelectModule, SalarySetup],
  styles: `mat-form-field { width: 100%; } .note { color: var(--mat-sys-on-surface-variant); font: var(--mat-sys-body-small); }`,
  template: `
    <ng-container *transloco="let t; prefix: 'salary'">
      <h2 mat-dialog-title>{{ t('dialog.title') }}</h2>
      <mat-dialog-content>
        <mat-form-field>
          <mat-label>{{ t('dialog.account') }}</mat-label>
          <mat-select [ngModel]="accountId()" (ngModelChange)="accountId.set($event)">
            @for (a of data.accounts; track a.id) { <mat-option [value]="a.id">{{ a.name }}</mat-option> }
          </mat-select>
        </mat-form-field>
        <app-salary-setup [currency]="data.currency" [initialNet]="data.monthlyNet" [initialSchedule]="data.schedule" (changed)="value.set($event)" />
        <p class="note">{{ t('dialog.note') }}</p>
      </mat-dialog-content>
      <mat-dialog-actions align="end">
        <button mat-button mat-dialog-close>{{ t('dialog.cancel') }}</button>
        <button mat-flat-button [disabled]="!value()?.valid || !accountId()" (click)="save()" data-testid="salary-save">{{ t('dialog.save') }}</button>
      </mat-dialog-actions>
    </ng-container>
  `,
})
export class SalaryDialog {
  readonly data = inject<SalaryDialogData>(MAT_DIALOG_DATA);
  private readonly ref = inject(MatDialogRef<SalaryDialog, SalaryDialogResult>);
  readonly accountId = signal(this.data.accountId ?? this.data.accounts[0]?.id ?? '');
  readonly value = signal<SalarySetupValue | null>(null);

  save() {
    const value = this.value();
    if (value?.valid) this.ref.close({ accountId: this.accountId(), value });
  }
}
