import { DataCard } from '../data/data-card';
import { BusinessCard } from '../business/business-card';
import { ProfileCard } from './profile-card';
import { InstallButton } from '../../shared/install-button';
import { InstallService } from '../../core/install/install.service';
import { ThemeService } from '../../core/theme/theme.service';
import { WhatsappCard } from '../receipts/whatsapp-card';
import { AccountSecurityCard } from './account-security-card';
import { Component, inject, signal } from '@angular/core';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatIconModule } from '@angular/material/icon';
import { MatSlideToggleModule } from '@angular/material/slide-toggle';
import { RouterLink } from '@angular/router';
import { TranslocoDirective } from '@jsverse/transloco';
import { AUTO_LOCK_OPTIONS, AutoLockService } from '../../core/crypto/auto-lock.service';
import { NotificationsService } from '../notifications/notifications.service';
import { MatSelectModule } from '@angular/material/select';
import { MatFormFieldModule } from '@angular/material/form-field';

@Component({
  selector: 'app-settings-page',
  imports: [BusinessCard, DataCard, ProfileCard, InstallButton, AccountSecurityCard, WhatsappCard, RouterLink, TranslocoDirective, MatButtonModule, MatCardModule, MatFormFieldModule, MatIconModule, MatSelectModule, MatSlideToggleModule],
  template: `
    <ng-container *transloco="let t; prefix: 'settings'">
      <section class="page">
        <h2>{{ t('title') }}</h2>
        <mat-card appearance="outlined" class="block">
          <mat-card-header>
            <mat-icon mat-card-avatar fontSet="material-symbols-outlined" aria-hidden="true">notifications</mat-icon>
            <mat-card-title>{{ t('push.title') }}</mat-card-title>
            <mat-card-subtitle>{{ t('push.subtitle') }}</mat-card-subtitle>
          </mat-card-header>
          <mat-card-content>
            @if (notifications.pushSupported) {
              <mat-slide-toggle [checked]="notifications.pushEnabled()" (change)="toggle($event.checked)" [disabled]="busy()">{{ t('push.toggle') }}</mat-slide-toggle>
            } @else {
              <p class="meta">{{ t('push.unsupported') }}</p>
            }
            @if (message(); as key) {
              <p class="meta" role="status">{{ t('push.' + key) }}</p>
            }
            <p class="meta">{{ t('push.privacy') }}</p>
          </mat-card-content>
        </mat-card>
        <mat-card appearance="outlined" class="block" data-testid="settings-install">
          <mat-card-header>
            <mat-icon mat-card-avatar fontSet="material-symbols-outlined" aria-hidden="true">install_mobile</mat-icon>
            <mat-card-title>{{ t('install.title') }}</mat-card-title>
          </mat-card-header>
          <mat-card-content>
            @if (install.installed()) {
              <p data-testid="install-installed">✓ {{ t('install.installed') }}</p>
            } @else if (install.mode()) {
              <p>{{ t('install.body') }}</p>
              <app-install-button style="flat" />
            } @else {
              <p class="meta" data-testid="install-unsupported">{{ t('install.unsupported') }}</p>
            }
          </mat-card-content>
        </mat-card>
        <app-profile-card />
        <app-business-card />
        <app-account-security-card />
        <app-data-card />
        <app-whatsapp-card />
        <mat-card appearance="outlined" class="block">
          <mat-card-header>
            <mat-icon mat-card-avatar fontSet="material-symbols-outlined" aria-hidden="true">contrast</mat-icon>
            <mat-card-title>{{ t('appearance.title') }}</mat-card-title>
          </mat-card-header>
          <mat-card-content>
            <mat-form-field subscriptSizing="dynamic" class="autolock">
              <mat-label>{{ t('appearance.theme') }}</mat-label>
              <mat-select [value]="theme.preference()" (selectionChange)="theme.set($event.value)" data-testid="theme-select">
                <mat-option value="system">{{ t('appearance.system') }}</mat-option>
                <mat-option value="light">{{ t('appearance.light') }}</mat-option>
                <mat-option value="dark">{{ t('appearance.dark') }}</mat-option>
              </mat-select>
            </mat-form-field>
          </mat-card-content>
        </mat-card>
        <mat-card appearance="outlined" class="block">
          <mat-card-header>
            <mat-icon mat-card-avatar fontSet="material-symbols-outlined" aria-hidden="true">lock</mat-icon>
            <mat-card-title>{{ t('security.title') }}</mat-card-title>
          </mat-card-header>
          <mat-card-content>
            <mat-form-field subscriptSizing="dynamic" class="autolock">
              <mat-label>{{ t('security.autoLock') }}</mat-label>
              <mat-select [value]="autoLock.minutes()" (selectionChange)="autoLock.setMinutes($event.value)">
                @for (m of lockOptions; track m) {
                  <mat-option [value]="m">{{ m === 0 ? t('security.never') : t('security.minutes', { n: m }) }}</mat-option>
                }
              </mat-select>
              <mat-hint>{{ t('security.autoLockHint') }}</mat-hint>
            </mat-form-field>
          </mat-card-content>
          <mat-card-actions>
            <a mat-button routerLink="/ajustes/clave">{{ t('security.passphrase') }}</a>
            <a mat-button routerLink="/hogar">{{ t('security.household') }}</a>
            <a mat-button routerLink="/cotizaciones">{{ t('security.rates') }}</a>
          </mat-card-actions>
        </mat-card>
      </section>
    </ng-container>
  `,
  styles: `
    .page { max-width: 720px; margin: 0 auto; padding: 24px 16px; }
    .block { margin: 16px 0; }
    .autolock { width: 100%; max-width: 360px; }
    mat-card-actions { flex-wrap: wrap; }
    .meta { color: var(--mat-sys-on-surface-variant); }
  `,
})
export class SettingsPage {
  readonly install = inject(InstallService);
  readonly theme = inject(ThemeService);
  readonly notifications = inject(NotificationsService);
  readonly autoLock = inject(AutoLockService);
  readonly lockOptions = AUTO_LOCK_OPTIONS;
  readonly busy = signal(false);
  readonly message = signal<string | null>(null);

  async toggle(on: boolean) {
    this.busy.set(true);
    try {
      if (on) this.message.set(await this.notifications.enablePush());
      else {
        await this.notifications.disablePush();
        this.message.set('disabled');
      }
    } finally {
      this.busy.set(false);
    }
  }
}
