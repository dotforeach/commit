import { Component, computed, inject } from '@angular/core';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatIconModule } from '@angular/material/icon';
import { TranslocoDirective } from '@jsverse/transloco';
import { InstallService } from '../core/install/install.service';
import { InstallButton } from './install-button';

/** Tarjeta de Inicio que invita a instalar Commit. Se cierra con ✕ y no vuelve a aparecer. */
@Component({
  selector: 'app-install-card',
  imports: [TranslocoDirective, MatButtonModule, MatCardModule, MatIconModule, InstallButton],
  styles: `mat-card-header { position: relative; } .close { position: absolute; top: -8px; right: -8px; }`,
  template: `
    <ng-container *transloco="let t; prefix: 'install'">
      @if (visible()) {
        <mat-card appearance="outlined" data-testid="install-card">
          <mat-card-header>
            <mat-icon mat-card-avatar fontSet="material-symbols-outlined" aria-hidden="true">install_mobile</mat-icon>
            <mat-card-title>{{ t('card.title') }}</mat-card-title>
            <mat-card-subtitle>{{ t('card.body') }}</mat-card-subtitle>
            <button mat-icon-button class="close" type="button" (click)="install.dismiss()" [attr.aria-label]="t('card.dismiss')" data-testid="install-dismiss">
              <mat-icon fontSet="material-symbols-outlined" aria-hidden="true">close</mat-icon>
            </button>
          </mat-card-header>
          <mat-card-actions align="end"><app-install-button style="flat" /></mat-card-actions>
        </mat-card>
      }
    </ng-container>
  `,
})
export class InstallCard {
  readonly install = inject(InstallService);
  readonly visible = computed(() => this.install.mode() !== null && !this.install.dismissed());
}
