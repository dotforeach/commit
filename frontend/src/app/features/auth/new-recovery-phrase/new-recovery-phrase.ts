import { Component, type OnDestroy, computed, inject, signal } from '@angular/core';
import { FormBuilder, ReactiveFormsModule, Validators } from '@angular/forms';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatCheckboxModule } from '@angular/material/checkbox';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatIconModule } from '@angular/material/icon';
import { MatInputModule } from '@angular/material/input';
import { MatProgressSpinnerModule } from '@angular/material/progress-spinner';
import { RouterLink } from '@angular/router';
import { TranslocoDirective, TranslocoService } from '@jsverse/transloco';
import { type Identity, wipeIdentity } from '../../../core/crypto/identity';
import { KeyVaultService, WrongPassphraseError } from '../../../core/crypto/key-vault.service';
import { generateRecoveryPhrase, pickCheckPositions, sameWord } from '../../../core/crypto/recovery-phrase';
import { RECOVERY_SHEET_FILENAME, recoverySheetPdf, type RecoverySheetLabels } from '../../../core/crypto/recovery-sheet';
import { SessionService } from '../../../core/session/session.service';
import { downloadBlob } from '../../../shared/download';
import { PasswordToggle } from '../../../shared/password-toggle/password-toggle';

type Stage = 'unlock' | 'show' | 'check' | 'done';

/**
 * Genera una frase de recuperación nueva (la anterior deja de servir). Pide la clave de descifrado
 * aunque la bóveda esté abierta (equipo desatendido) y verifica 3 palabras antes de activarla.
 */
@Component({
  selector: 'app-new-recovery-phrase',
  imports: [
    PasswordToggle,
    ReactiveFormsModule,
    RouterLink,
    TranslocoDirective,
    MatButtonModule,
    MatCardModule,
    MatCheckboxModule,
    MatFormFieldModule,
    MatIconModule,
    MatInputModule,
    MatProgressSpinnerModule,
  ],
  templateUrl: './new-recovery-phrase.html',
  styleUrl: '../_auth-shared.scss',
})
export class NewRecoveryPhrase implements OnDestroy {
  private readonly vault = inject(KeyVaultService);
  private readonly session = inject(SessionService);
  private readonly transloco = inject(TranslocoService);
  private readonly fb = inject(FormBuilder).nonNullable;
  private identity: Identity | null = null;

  readonly stage = signal<Stage>('unlock');
  readonly busy = signal(false);
  readonly error = signal<string | null>(null);
  readonly copied = signal(false);
  readonly phrase = signal<string[]>([]);
  readonly positions = signal(pickCheckPositions());
  readonly phraseText = computed(() => this.phrase().join(' '));

  readonly unlockForm = this.fb.group({ passphrase: ['', Validators.required] });
  readonly saved = this.fb.group({ confirmed: [false, Validators.requiredTrue] });
  readonly check = this.fb.group({ w0: ['', Validators.required], w1: ['', Validators.required], w2: ['', Validators.required] });

  async unlock() {
    if (this.unlockForm.invalid || this.busy()) return;
    this.busy.set(true);
    this.error.set(null);
    try {
      const me = this.session.me() ?? (await this.session.load());
      this.identity = await this.vault.openWithPassphrase(me, this.unlockForm.controls.passphrase.value);
      this.unlockForm.reset();
      this.phrase.set(generateRecoveryPhrase());
      this.stage.set('show');
    } catch (e) {
      this.error.set(e instanceof WrongPassphraseError ? 'errors.wrongPassphrase' : 'errors.generic');
    } finally {
      this.busy.set(false);
    }
  }

  async copyPhrase() {
    await navigator.clipboard.writeText(this.phraseText());
    this.copied.set(true);
  }

  async downloadPhrase() {
    const me = this.session.me() ?? (await this.session.load());
    const labels = this.transloco.translateObject('recoverySheet') as RecoverySheetLabels;
    downloadBlob(RECOVERY_SHEET_FILENAME, await recoverySheetPdf(this.phrase(), me.user, labels));
  }

  toCheck() {
    if (this.saved.valid) this.stage.set('check');
  }

  checkMatches(): boolean {
    const [a, b, c] = this.positions();
    const { w0, w1, w2 } = this.check.getRawValue();
    const words = this.phrase();
    return sameWord(w0, words[a]) && sameWord(w1, words[b]) && sameWord(w2, words[c]);
  }

  async save() {
    if (!this.identity || !this.checkMatches() || this.busy()) return;
    this.busy.set(true);
    this.error.set(null);
    try {
      const me = this.session.me() ?? (await this.session.load());
      await this.session.updateKeys(await this.vault.buildRecoveryChange(me, this.identity, this.phrase()));
      await this.forget();
      this.stage.set('done');
    } catch {
      this.error.set('errors.generic');
    } finally {
      this.busy.set(false);
    }
  }

  ngOnDestroy() {
    void this.forget();
  }

  /** Borra de memoria las claves privadas abiertas y la frase. */
  private async forget() {
    const identity = this.identity;
    this.identity = null;
    this.phrase.set([]);
    if (identity) await wipeIdentity(identity);
  }
}
