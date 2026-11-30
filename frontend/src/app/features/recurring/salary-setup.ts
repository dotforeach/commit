import { Component, computed, effect, input, output, signal, untracked } from '@angular/core';
import { FormsModule } from '@angular/forms';
import { MatCheckboxModule } from '@angular/material/checkbox';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatInputModule } from '@angular/material/input';
import { MatRadioModule } from '@angular/material/radio';
import { TranslocoDirective } from '@jsverse/transloco';
import { formatMoney, toInputValue } from '../../core/money/decimal';
import {
  BIWEEKLY_PRESETS,
  type BiweeklyPreset,
  isValidSchedule,
  monthlyNet,
  netFromGross,
  type PaySchedule,
  presetOf,
  type SalaryPart,
  splitSalary,
} from './salary-schedule';

export interface SalarySetupValue {
  valid: boolean;
  monthlyNet: string | null;
  schedule: PaySchedule;
  parts: SalaryPart[];
}

type Currency = { code: string; symbol: string; decimals: number };
const USD: Currency = { code: 'USD', symbol: '$', decimals: 2 };
/** Los descuentos de ley son los de Panamá: solo se ofrecen en hogares en dólares o balboas. */
const PANAMA_CURRENCIES = new Set(['USD', 'PAB']);

/**
 * Sueldo: monto (neto, o bruto con los descuentos de ley de Panamá) y cuándo se cobra
 * (mensual, o quincenal con presets 15 y 30, 10 y 25 o días a elección).
 */
@Component({
  selector: 'app-salary-setup',
  imports: [FormsModule, TranslocoDirective, MatCheckboxModule, MatFormFieldModule, MatInputModule, MatRadioModule],
  styles: `
    :host { display: grid; gap: 4px; }
    .row { display: grid; grid-template-columns: repeat(auto-fit, minmax(160px, 1fr)); gap: 0 12px; }
    mat-form-field { width: 100%; }
    .breakdown { margin: 8px 0; padding: 10px 14px; border-radius: 12px; background: var(--mat-sys-surface-container-low); font: var(--mat-sys-body-medium); }
    .breakdown div { display: flex; justify-content: space-between; gap: 12px; }
    .breakdown .net { margin-top: 4px; padding-top: 4px; border-top: 1px solid var(--mat-sys-outline-variant); font-weight: 600; }
    mat-radio-group { display: flex; flex-wrap: wrap; gap: 4px 16px; margin: 4px 0 8px; }
    .summary { margin: 0; color: var(--mat-sys-on-surface-variant); font: var(--mat-sys-body-medium); }
    .legend { font: var(--mat-sys-label-large); margin-top: 4px; }
  `,
  template: `
    <ng-container *transloco="let t; prefix: 'salary'">
      @if (taxesAvailable()) {
        <mat-checkbox [ngModel]="gross()" (ngModelChange)="gross.set($event)" data-testid="salary-gross">{{ t('gross.toggle') }}</mat-checkbox>
      }
      <mat-form-field subscriptSizing="dynamic">
        <mat-label>{{ gross() ? t('gross.amount') : t('net.amount') }}</mat-label>
        <span matTextPrefix>{{ currency().symbol }}&nbsp;</span>
        <input matInput inputmode="decimal" [ngModel]="amount()" (ngModelChange)="amount.set($event)" data-testid="salary-amount" />
        <mat-hint>{{ gross() ? t('gross.hint') : t('net.hint') }}</mat-hint>
      </mat-form-field>

      @if (breakdown(); as b) {
        <div class="breakdown" data-testid="salary-breakdown">
          <div><span>{{ t('gross.ss') }}</span><span>-{{ money(b.socialSecurity) }}</span></div>
          <div><span>{{ t('gross.se') }}</span><span>-{{ money(b.educationInsurance) }}</span></div>
          <div><span>{{ t('gross.isr') }}</span><span>{{ b.incomeTax ? '-' + money(b.incomeTax) : '—' }}</span></div>
          <div class="net"><span>{{ t('gross.net') }}</span><span data-testid="salary-net">{{ money(b.net) }}</span></div>
        </div>
      }

      <span class="legend" id="salary-frequency">{{ t('frequency.label') }}</span>
      <mat-radio-group aria-labelledby="salary-frequency" [ngModel]="kind()" (ngModelChange)="kind.set($event)">
        <mat-radio-button value="monthly" data-testid="salary-monthly">{{ t('frequency.monthly') }}</mat-radio-button>
        <mat-radio-button value="biweekly" data-testid="salary-biweekly">{{ t('frequency.biweekly') }}</mat-radio-button>
      </mat-radio-group>

      @if (kind() === 'monthly') {
        <mat-form-field>
          <mat-label>{{ t('day') }}</mat-label>
          <input matInput type="number" min="1" max="31" [ngModel]="day()" (ngModelChange)="day.set(+$event)" data-testid="salary-day" />
        </mat-form-field>
      } @else {
        <div class="row">
          <mat-form-field>
            <mat-label>{{ t('preset.label') }}</mat-label>
            <select matNativeControl [ngModel]="preset()" (ngModelChange)="choosePreset($event)" data-testid="salary-preset">
              @for (p of presets; track p.key) { <option [value]="p.key">{{ t('preset.' + p.key) }}</option> }
              <option value="custom">{{ t('preset.custom') }}</option>
            </select>
          </mat-form-field>
          @if (preset() === 'custom') {
            <mat-form-field>
              <mat-label>{{ t('firstDay') }}</mat-label>
              <input matInput type="number" min="1" max="31" [ngModel]="days()[0]" (ngModelChange)="setDay(0, +$event)" data-testid="salary-day-1" />
            </mat-form-field>
            <mat-form-field>
              <mat-label>{{ t('secondDay') }}</mat-label>
              <input matInput type="number" min="1" max="31" [ngModel]="days()[1]" (ngModelChange)="setDay(1, +$event)" data-testid="salary-day-2" />
            </mat-form-field>
          }
        </div>
      }

      @if (value().valid) {
        <p class="summary" data-testid="salary-summary">
          @if (value().parts.length === 1) {
            {{ t('summary.monthly', { amount: money(value().parts[0].amount), day: value().parts[0].dayOfMonth }) }}
          } @else {
            {{ t('summary.biweekly', { first: money(value().parts[0].amount), firstDay: value().parts[0].dayOfMonth, second: money(value().parts[1].amount), secondDay: value().parts[1].dayOfMonth }) }}
          }
        </p>
      } @else if (!scheduleValid()) {
        <p class="summary" role="alert">{{ t('invalidDays') }}</p>
      }
    </ng-container>
  `,
})
export class SalarySetup {
  /** Para editar un sueldo ya configurado (neto mensual y calendario). */
  readonly initialNet = input<string | null>(null);
  readonly initialSchedule = input<PaySchedule | null>(null);
  readonly currency = input<Currency>(USD);
  readonly changed = output<SalarySetupValue>();

  readonly presets = BIWEEKLY_PRESETS;
  readonly amount = signal('');
  readonly gross = signal(false);
  readonly kind = signal<'monthly' | 'biweekly'>('monthly');
  readonly day = signal(1);
  readonly preset = signal<BiweeklyPreset>('15-30');
  readonly days = signal<[number, number]>([15, 30]);

  readonly taxesAvailable = computed(() => PANAMA_CURRENCIES.has(this.currency().code));
  private readonly isGross = computed(() => this.gross() && this.taxesAvailable());
  readonly breakdown = computed(() => {
    if (!this.isGross()) return null;
    const net = monthlyNet(this.amount(), false);
    return net ? netFromGross(net) : null;
  });
  readonly schedule = computed<PaySchedule>(() => (this.kind() === 'monthly' ? { kind: 'monthly', day: this.day() } : { kind: 'biweekly', days: this.days() }));
  readonly scheduleValid = computed(() => isValidSchedule(this.schedule()));
  readonly value = computed<SalarySetupValue>(() => {
    const net = monthlyNet(this.amount(), this.isGross());
    const valid = net !== null && this.scheduleValid();
    return { valid, monthlyNet: net, schedule: this.schedule(), parts: valid ? splitSalary(net, this.schedule()) : [] };
  });

  constructor() {
    // Precarga (una vez) al editar un sueldo existente
    effect(() => {
      const net = this.initialNet();
      const schedule = this.initialSchedule();
      untracked(() => {
        if (net) this.amount.set(toInputValue(net));
        if (schedule?.kind === 'monthly') {
          this.kind.set('monthly');
          this.day.set(schedule.day);
        } else if (schedule) {
          this.kind.set('biweekly');
          this.days.set(schedule.days);
          this.preset.set(presetOf(schedule.days));
        }
      });
    });
    effect(() => this.changed.emit(this.value()));
  }

  choosePreset(key: BiweeklyPreset) {
    this.preset.set(key);
    const preset = BIWEEKLY_PRESETS.find((p) => p.key === key);
    if (preset) this.days.set(preset.days);
  }

  setDay(index: 0 | 1, day: number) {
    this.days.update((d) => (index === 0 ? [day, d[1]] : [d[0], day]));
  }

  money(amount: string | number) {
    const value = typeof amount === 'number' ? amount.toFixed(2) : amount;
    return formatMoney(value, this.currency());
  }
}
