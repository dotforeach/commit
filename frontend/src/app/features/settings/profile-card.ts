import { HttpClient } from '@angular/common/http';
import { Component, inject, signal, type OnInit } from '@angular/core';
import { FormControl, ReactiveFormsModule } from '@angular/forms';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatInputModule } from '@angular/material/input';
import { MatSlideToggleModule } from '@angular/material/slide-toggle';
import { MatSnackBar } from '@angular/material/snack-bar';
import { TranslocoDirective, TranslocoService } from '@jsverse/transloco';
import { firstValueFrom } from 'rxjs';
import { SessionService } from '../../core/session/session.service';
import { normalizeUsername, usernameAvailable, usernameFormat } from '../../shared/username';

/** Nombre de usuario (@ana) y si aparezco en las búsquedas al invitar. */
@Component({
  selector: 'app-profile-card',
  imports: [ReactiveFormsModule, TranslocoDirective, MatButtonModule, MatCardModule, MatFormFieldModule, MatInputModule, MatSlideToggleModule],
  template: `
    <mat-card appearance="outlined" *transloco="let t; prefix: 'profile'" data-testid="profile-card">
      <mat-card-header>
        <mat-card-title>{{ t('title') }}</mat-card-title>
        <mat-card-subtitle>{{ t('subtitle') }}</mat-card-subtitle>
      </mat-card-header>
      <mat-card-content>
        <form (submit)="$event.preventDefault(); save()" style="display: flex; gap: 8px; align-items: flex-start; flex-wrap: wrap">
          <mat-form-field style="flex: 1 1 220px">
            <mat-label>{{ t('username') }}</mat-label>
            <span matTextPrefix>&#64;</span>
            <input matInput [formControl]="username" autocapitalize="none" spellcheck="false" autocomplete="username" data-testid="profile-username" (input)="username.markAsTouched()" />
            @if (username.hasError('usernameTaken')) {
              <mat-error>{{ t('taken') }}</mat-error>
            } @else if (username.hasError('usernameFormat') || username.hasError('required')) {
              <mat-error>{{ t('format') }}</mat-error>
            } @else {
              <mat-hint>{{ t('hint') }}</mat-hint>
            }
          </mat-form-field>
          <button mat-flat-button type="submit" style="margin-top: 8px" [disabled]="username.invalid || username.pending || busy() || unchanged()" data-testid="profile-save">{{ t('save') }}</button>
        </form>
        <mat-slide-toggle [checked]="discoverable()" (change)="setDiscoverable($event.checked)" data-testid="profile-discoverable">{{ t('discoverable') }}</mat-slide-toggle>
        <p style="margin: 4px 0 0; color: var(--mat-sys-on-surface-variant); font: var(--mat-sys-body-small)">{{ t('discoverableHelp') }}</p>
      </mat-card-content>
    </mat-card>
  `,
})
export class ProfileCard implements OnInit {
  private readonly http = inject(HttpClient);
  private readonly session = inject(SessionService);
  private readonly snack = inject(MatSnackBar);
  private readonly transloco = inject(TranslocoService);

  private readonly current = () => this.session.me()?.user.username ?? null;
  readonly username = new FormControl('', { nonNullable: true, validators: [usernameFormat(true)], asyncValidators: [usernameAvailable(this.http, this.current)] });
  readonly discoverable = signal(true);
  readonly busy = signal(false);

  ngOnInit() {
    const u = this.session.me()?.user;
    this.username.setValue(u?.username ?? '');
    this.discoverable.set(u?.discoverable ?? true);
  }

  unchanged() {
    return normalizeUsername(this.username.value) === this.current();
  }

  async save() {
    const username = normalizeUsername(this.username.value);
    this.busy.set(true);
    try {
      await firstValueFrom(this.http.put('/api/me/username', { username }));
      await this.session.load();
      this.snack.open(this.transloco.translate('profile.saved', { username }), undefined, { duration: 3000 });
    } catch {
      this.snack.open(this.transloco.translate('profile.error'), undefined, { duration: 5000 });
    } finally {
      this.busy.set(false);
    }
  }

  async setDiscoverable(value: boolean) {
    this.discoverable.set(value);
    try {
      await firstValueFrom(this.http.put('/api/me/discoverable', { discoverable: value }));
      await this.session.load();
    } catch {
      this.discoverable.set(!value);
      this.snack.open(this.transloco.translate('profile.error'), undefined, { duration: 5000 });
    }
  }
}
