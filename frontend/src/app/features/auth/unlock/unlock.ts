import { DecryptText, RevealGate } from '../../../shared/decrypt-text/decrypt-text';
import { PasswordToggle } from '../../../shared/password-toggle/password-toggle';
import { Component, computed, inject, signal } from '@angular/core';
import { FormBuilder, ReactiveFormsModule, Validators } from '@angular/forms';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatIconModule } from '@angular/material/icon';
import { MatInputModule } from '@angular/material/input';
import { MatProgressSpinnerModule } from '@angular/material/progress-spinner';
import { Router, RouterLink } from '@angular/router';
import { TranslocoDirective } from '@jsverse/transloco';
import { AuthService } from '../../../core/auth/auth.service';
import { takeReturnUrl } from '../../../core/auth/guards';
import { AutoLockService } from '../../../core/crypto/auto-lock.service';
import { KeyVaultService, WrongPassphraseError } from '../../../core/crypto/key-vault.service';
import { PqMigrationService } from '../../../core/crypto/pq-migration.service';
import { BackendWake } from '../../../core/net/wake-retry.interceptor';
import { SessionService } from '../../../core/session/session.service';

/** Sin respuesta tras esto, se avisa que el servidor está despertando. */
const SLOW_MS = 2500;

@Component({
  // Al volver a una pestaña que quedó dormida, el servidor también se durmió: despertarlo ya.
  host: { '(document:visibilitychange)': 'onVisibility()' },
  selector: 'app-unlock',
  imports: [PasswordToggle, DecryptText, 
    ReactiveFormsModule,
    RouterLink,
    TranslocoDirective,
    MatButtonModule,
    MatCardModule,
    MatFormFieldModule,
    MatIconModule,
    MatInputModule,
    MatProgressSpinnerModule,
  ],
  templateUrl: './unlock.html',
  styleUrl: '../_auth-shared.scss',
})
export class Unlock {
  private readonly vault = inject(KeyVaultService);
  private readonly session = inject(SessionService);
  private readonly auth = inject(AuthService);
  private readonly router = inject(Router);
  private readonly pq = inject(PqMigrationService);
  readonly autoLock = inject(AutoLockService);
  private readonly wake = inject(BackendWake);

  /** El proxy responde 502/503 mientras arranca, o el pedido queda en espera sin responder. */
  private readonly slow = signal(false);
  readonly waking = computed(() => this.wake.waking() || this.slow());
  private contacting: Promise<boolean> | null = null;

  readonly busy = signal(false);
  readonly error = signal<string | null>(null);
  /** Animación de descifrado: trabajando → listo (y recién ahí se navega). */
  readonly phase = signal<'working' | 'done' | null>(null);
  readonly gate = new RevealGate();
  readonly form = inject(FormBuilder).nonNullable.group({ passphrase: ['', Validators.required] });

  constructor() {
    void this.contactServer();
  }

  onVisibility() {
    if (document.visibilityState === 'visible' && !this.busy()) void this.contactServer();
  }

  /**
   * Trae el perfil vigente (con las claves cifradas), despertando al servidor si hace falta.
   * `false` si no respondió. Sin conexión vale la copia guardada en el dispositivo.
   */
  private contactServer(): Promise<boolean> {
    this.contacting ??= (async () => {
      const timer = setTimeout(() => this.slow.set(true), SLOW_MS);
      try {
        await this.session.load();
        return true;
      } catch {
        return false;
      } finally {
        clearTimeout(timer);
        this.slow.set(false);
        this.contacting = null;
      }
    })();
    return this.contacting;
  }

  async submit() {
    if (this.form.invalid || this.busy()) return;
    this.busy.set(true);
    this.error.set(null);
    let reached = false;
    try {
      // Antes de comparar la clave: con datos viejos (la pestaña durmió horas) podría dar por
      // incorrecta una clave que en otro dispositivo ya se cambió.
      reached = await this.contactServer();
      const me = this.session.me();
      if (!me) {
        this.error.set('errors.unreachable');
        return;
      }
      this.phase.set('working');
      await this.vault.unlockWithPassphrase(me, this.form.controls.passphrase.value);
      this.form.reset();
      // Migración poscuántica (publicar la clave X-Wing y volver a envolver mis claves de hogar)
      await this.pq.run();
      const shown = this.gate.wait();
      this.phase.set('done');
      await shown;
      await this.router.navigateByUrl(takeReturnUrl() ?? '/inicio');
    } catch (e) {
      this.phase.set(null);
      // Sin haber podido consultar al servidor no se afirma que la clave esté mal.
      const wrong = reached ? 'errors.wrongPassphrase' : 'errors.unreachable';
      this.error.set(e instanceof WrongPassphraseError ? wrong : 'errors.generic');
    } finally {
      this.busy.set(false);
    }
  }

  async logout() {
    await this.vault.lock();
    await this.auth.logout();
    this.session.clear();
    await this.router.navigate(['/ingresar']);
  }
}
