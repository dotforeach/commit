import { Component, inject } from '@angular/core';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { RouterLink } from '@angular/router';
import { TranslocoDirective } from '@jsverse/transloco';
import { BusinessService } from './business.service';

/** Acceso a Negocio desde Ajustes (el módulo se activa al crear el perfil del negocio). */
@Component({
  selector: 'app-business-card',
  imports: [RouterLink, TranslocoDirective, MatButtonModule, MatCardModule],
  template: `
    <mat-card appearance="outlined" *transloco="let t; prefix: 'negocio'" data-testid="business-card">
      <mat-card-header>
        <mat-card-title>{{ t('card.title') }}</mat-card-title>
        <mat-card-subtitle>{{ t('card.subtitle') }}</mat-card-subtitle>
      </mat-card-header>
      <mat-card-content>
        <p>{{ business.enabled() ? t('card.on') : t('card.off') }}</p>
      </mat-card-content>
      <mat-card-actions>
        <a mat-stroked-button routerLink="/negocio" data-testid="business-open">{{ business.enabled() ? t('card.open') : t('card.enable') }}</a>
      </mat-card-actions>
    </mat-card>
  `,
})
export class BusinessCard {
  readonly business = inject(BusinessService);
}
