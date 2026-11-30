import { Component, inject, input, signal } from '@angular/core';
import { MatButtonModule } from '@angular/material/button';
import { MatIconModule } from '@angular/material/icon';
import { TranslocoDirective } from '@jsverse/transloco';
import { InstallService } from '../core/install/install.service';

/**
 * Botón "Instalar Commit". En Chrome/Android abre la ventana de instalación; en iPhone muestra
 * los pasos. No se muestra si no se puede instalar o si ya está instalada.
 */
@Component({
  selector: 'app-install-button',
  imports: [TranslocoDirective, MatButtonModule, MatIconModule],
  styles: `
    :host { display: contents; }
    .steps { margin: 8px 0 0; padding: 12px 16px 12px 32px; border-radius: 12px; background: var(--mat-sys-surface-container); font: var(--mat-sys-body-medium); text-align: left; }
    .steps li + li { margin-top: 4px; }
    .steps mat-icon { font-size: 18px; width: 18px; height: 18px; vertical-align: -3px; }
  `,
  template: `
    <ng-container *transloco="let t; prefix: 'install'">
      @if (install.mode(); as mode) {
        @if (style() === 'flat') {
          <button mat-flat-button type="button" (click)="go(mode)" data-testid="install-button">
            <mat-icon fontSet="material-symbols-outlined" aria-hidden="true">install_mobile</mat-icon>{{ t('button') }}
          </button>
        } @else {
          <button mat-stroked-button type="button" (click)="go(mode)" data-testid="install-button">
            <mat-icon fontSet="material-symbols-outlined" aria-hidden="true">install_mobile</mat-icon>{{ t('button') }}
          </button>
        }
        @if (showSteps()) {
          <ol class="steps" data-testid="install-ios-steps">
            <li>{{ t('ios.share') }} <mat-icon fontSet="material-symbols-outlined" aria-hidden="true">ios_share</mat-icon></li>
            <li>{{ t('ios.add') }}</li>
            <li>{{ t('ios.confirm') }}</li>
          </ol>
        }
      }
    </ng-container>
  `,
})
export class InstallButton {
  readonly install = inject(InstallService);
  readonly style = input<'flat' | 'stroked'>('stroked');
  readonly showSteps = signal(false);

  async go(mode: 'prompt' | 'ios') {
    if (mode === 'ios') this.showSteps.update((v) => !v);
    else await this.install.install();
  }
}
