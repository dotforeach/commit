import { Component, inject, signal } from '@angular/core';
import { FormBuilder, ReactiveFormsModule, Validators } from '@angular/forms';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatIconModule } from '@angular/material/icon';
import { MatInputModule } from '@angular/material/input';
import { RouterLink } from '@angular/router';
import { TranslocoDirective } from '@jsverse/transloco';
import { WrongRecoveryPhraseError } from '../../../core/crypto/key-vault.service';
import { PqMigrationService } from '../../../core/crypto/pq-migration.service';
import { normalizeRecoveryPhrase } from '../../../core/crypto/recovery-phrase';
import { DecryptText, RevealGate } from '../../../shared/decrypt-text/decrypt-text';

/**
 * Último paso de la migración poscuántica: escribir la frase de recuperación una vez, para que la
 * clave X-Wing también quede sellada con ella. Recién entonces se borran los envoltorios X25519.
 */
@Component({
  selector: 'app-pq-activate',
  imports: [ReactiveFormsModule, RouterLink, TranslocoDirective, DecryptText, MatButtonModule, MatCardModule, MatFormFieldModule, MatIconModule, MatInputModule],
  styleUrl: '../_auth-shared.scss',
  template: `
    <ng-container *transloco="let t; prefix: 'pqActivate'">
      <mat-card class="auth-card" appearance="outlined" data-testid="pq-activate">
        <mat-card-header>
          <mat-icon mat-card-avatar fontSet="material-symbols-outlined" aria-hidden="true">shield</mat-icon>
          <mat-card-title>{{ t('title') }}</mat-card-title>
          <mat-card-subtitle>{{ t('subtitle') }}</mat-card-subtitle>
        </mat-card-header>
        <mat-card-content>
          @switch (pq.status()) {
            @case ('complete') {
              @if (phase(); as p) {
                <app-decrypt-text [text]="t(p === 'done' ? 'done' : 'working')" [done]="p === 'done'" (revealed)="p === 'done' && gate.fire()" />
              }
              <p data-testid="pq-active">{{ t('active') }}</p>
              <div class="actions"><a mat-flat-button routerLink="/inicio">{{ t('home') }}</a></div>
            }
            @case ('none') {
              <p>{{ t('notYet') }}</p>
              <div class="actions"><a mat-button routerLink="/ajustes">{{ t('back') }}</a></div>
            }
            @default {
              <div class="callout">
                <mat-icon fontSet="material-symbols-outlined" aria-hidden="true">info</mat-icon>
                <div>
                  <p>{{ t('why') }}</p>
                  <p>{{ t('once') }}</p>
                </div>
              </div>
              <form [formGroup]="form" class="form" (ngSubmit)="submit()">
                <mat-form-field>
                  <mat-label>{{ t('phrase') }}</mat-label>
                  <textarea matInput formControlName="phrase" rows="5" autocomplete="off" autocapitalize="none" spellcheck="false" data-testid="pq-phrase"></textarea>
                  <mat-hint>{{ t('phraseHint') }}</mat-hint>
                </mat-form-field>
                @if (phase(); as p) {
                  <app-decrypt-text [text]="t(p === 'done' ? 'done' : 'working')" [done]="p === 'done'" (revealed)="p === 'done' && gate.fire()" />
                }
                @if (error(); as key) {
                  <p class="error" role="alert">{{ t(key) }}</p>
                }
                <div class="actions">
                  <a mat-button routerLink="/ajustes">{{ t('later') }}</a>
                  <button mat-flat-button type="submit" [disabled]="busy() || form.invalid" data-testid="pq-submit">{{ t('submit') }}</button>
                </div>
              </form>
            }
          }
        </mat-card-content>
      </mat-card>
    </ng-container>
  `,
})
export class PqActivate {
  readonly pq = inject(PqMigrationService);
  readonly busy = signal(false);
  readonly error = signal<string | null>(null);
  readonly phase = signal<'working' | 'done' | null>(null);
  readonly gate = new RevealGate();
  readonly form = inject(FormBuilder).nonNullable.group({ phrase: ['', Validators.required] });

  async submit() {
    if (this.form.invalid || this.busy()) return;
    const phrase = normalizeRecoveryPhrase(this.form.controls.phrase.value);
    if (!phrase) {
      this.error.set('errors.invalidPhrase');
      return;
    }
    this.busy.set(true);
    this.error.set(null);
    this.phase.set('working');
    try {
      await this.pq.completeWithPhrase(phrase);
      this.form.reset();
      const shown = this.gate.wait();
      this.phase.set('done');
      await shown;
    } catch (e) {
      this.phase.set(null);
      this.error.set(e instanceof WrongRecoveryPhraseError ? 'errors.wrongPhrase' : 'errors.generic');
    } finally {
      this.busy.set(false);
    }
  }
}
