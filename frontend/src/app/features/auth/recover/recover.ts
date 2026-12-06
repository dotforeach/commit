import { PasswordToggle } from '../../../shared/password-toggle/password-toggle';
import { Component, inject, signal } from '@angular/core';
import { FormBuilder, ReactiveFormsModule, Validators } from '@angular/forms';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatIconModule } from '@angular/material/icon';
import { MatInputModule } from '@angular/material/input';
import { MatProgressSpinnerModule } from '@angular/material/progress-spinner';
import { Router, RouterLink } from '@angular/router';
import { TranslocoDirective } from '@jsverse/transloco';
import type { Identity } from '../../../core/crypto/identity';
import { KeyVaultService, WrongRecoveryPhraseError } from '../../../core/crypto/key-vault.service';
import { DecryptText, RevealGate } from '../../../shared/decrypt-text/decrypt-text';
import { PqMigrationService } from '../../../core/crypto/pq-migration.service';
import { normalizeRecoveryPhrase } from '../../../core/crypto/recovery-phrase';
import { SessionService } from '../../../core/session/session.service';
import { matchValidator } from '../../../shared/validators';

/** "Olvidé mi clave de descifrado": la frase abre las claves y se define una clave nueva. */
@Component({
  selector: 'app-recover',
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
  templateUrl: './recover.html',
  styleUrl: '../_auth-shared.scss',
})
export class Recover {
  private readonly fb = inject(FormBuilder).nonNullable;
  private readonly vault = inject(KeyVaultService);
  private readonly session = inject(SessionService);
  private readonly router = inject(Router);
  private readonly pq = inject(PqMigrationService);

  readonly busy = signal(false);
  readonly error = signal<string | null>(null);
  /** Animación: qué se está haciendo (descifrar con la frase o proteger con la clave nueva) y si terminó. */
  readonly phase = signal<{ step: 'open' | 'protect'; done: boolean } | null>(null);
  readonly gate = new RevealGate();
  /** Claves abiertas con la frase, a la espera de la clave nueva (solo en memoria). */
  readonly identity = signal<Identity | null>(null);

  readonly phraseForm = this.fb.group({ phrase: ['', Validators.required] });
  readonly newPassphrase = this.fb.group(
    {
      passphrase: ['', [Validators.required, Validators.minLength(12)]],
      passphraseConfirm: ['', Validators.required],
    },
    { validators: matchValidator('passphrase', 'passphraseConfirm') },
  );

  async openWithPhrase() {
    if (this.phraseForm.invalid || this.busy()) return;
    const phrase = normalizeRecoveryPhrase(this.phraseForm.controls.phrase.value);
    if (!phrase) {
      this.error.set('errors.invalidPhrase');
      return;
    }
    await this.run('open', async () => {
      const me = this.session.me() ?? (await this.session.load());
      const identity = await this.vault.openWithRecoveryPhrase(me, phrase);
      await this.finish('open');
      this.identity.set(identity);
      this.phraseForm.reset();
    });
  }

  async setNewPassphrase() {
    const identity = this.identity();
    if (!identity || this.newPassphrase.invalid || this.busy()) return;
    await this.run('protect', async () => {
      const me = this.session.me() ?? (await this.session.load());
      const request = await this.vault.buildPassphraseChange(me, identity, this.newPassphrase.controls.passphrase.value);
      const updated = await this.session.updateKeys(request);
      await this.vault.unlockWithIdentity(updated, identity);
      await this.pq.run();
      this.newPassphrase.reset();
      await this.finish('protect');
      await this.router.navigate(['/inicio']);
    });
  }

  /** Muestra el texto final y espera a que termine de revelarse. */
  private async finish(step: 'open' | 'protect') {
    const shown = this.gate.wait();
    this.phase.set({ step, done: true });
    await shown;
  }

  private async run(step: 'open' | 'protect', fn: () => Promise<void>) {
    this.busy.set(true);
    this.error.set(null);
    this.phase.set({ step, done: false });
    try {
      await fn();
    } catch (e) {
      this.error.set(e instanceof WrongRecoveryPhraseError ? 'errors.wrongPhrase' : 'errors.generic');
    } finally {
      this.phase.set(null);
      this.busy.set(false);
    }
  }
}
