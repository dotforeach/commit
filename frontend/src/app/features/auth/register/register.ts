import { PasswordToggle } from '../../../shared/password-toggle/password-toggle';
import { normalizeUsername, usernameAvailable, usernameFormat } from '../../../shared/username';
import { Component, computed, inject, signal } from '@angular/core';
import { FormBuilder, ReactiveFormsModule, Validators } from '@angular/forms';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatCheckboxModule } from '@angular/material/checkbox';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatIconModule } from '@angular/material/icon';
import { MatInputModule } from '@angular/material/input';
import { MatProgressSpinnerModule } from '@angular/material/progress-spinner';
import { MatSelectModule } from '@angular/material/select';
import { MatStepperModule } from '@angular/material/stepper';
import { HttpClient, HttpErrorResponse } from '@angular/common/http';
import { Router, RouterLink } from '@angular/router';
import { TranslocoDirective, TranslocoService } from '@jsverse/transloco';
import { RegistrationService } from '../../../core/auth/registration.service';
import { generateRecoveryPhrase, pickCheckPositions, sameWord } from '../../../core/crypto/recovery-phrase';
import { RECOVERY_SHEET_FILENAME, recoverySheetPdf, type RecoverySheetLabels } from '../../../core/crypto/recovery-sheet';
import { downloadBlob } from '../../../shared/download';
import { differentFrom, matchValidator } from '../../../shared/validators';

/** Panamá primero (dólar); el resto, por cercanía. */
const CURRENCIES = ['USD', 'PAB', 'COP', 'CRC', 'MXN', 'GTQ', 'DOP', 'HNL', 'NIO', 'PEN', 'BRL', 'CLP', 'ARS', 'UYU', 'PYG', 'BOB', 'EUR'];

@Component({
  selector: 'app-register',
  imports: [PasswordToggle, 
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
    MatSelectModule,
    MatStepperModule,
  ],
  templateUrl: './register.html',
  styleUrl: './register.scss',
})
export class Register {
  private readonly fb = inject(FormBuilder).nonNullable;
  private readonly registration = inject(RegistrationService);
  private readonly router = inject(Router);
  private readonly transloco = inject(TranslocoService);

  readonly currencies = CURRENCIES;
  readonly phrase = signal(generateRecoveryPhrase());
  readonly positions = signal(pickCheckPositions());
  readonly copied = signal(false);
  readonly busy = signal(false);
  readonly error = signal<string | null>(null);
  readonly phraseText = computed(() => this.phrase().join(' '));

  readonly account = this.fb.group(
    {
      displayName: ['', [Validators.required, Validators.maxLength(80)]],
      username: ['', { validators: [usernameFormat()], asyncValidators: [usernameAvailable(inject(HttpClient))], updateOn: 'change' as const }],
      email: ['', [Validators.required, Validators.email]],
      baseCurrency: ['USD', Validators.required],
      password: ['', [Validators.required, Validators.minLength(10)]],
      passwordConfirm: ['', Validators.required],
    },
    { validators: matchValidator('password', 'passwordConfirm') },
  );

  readonly decryption = this.fb.group(
    {
      passphrase: [
        '',
        [Validators.required, Validators.minLength(12), differentFrom(() => this.account.controls.password.value)],
      ],
      passphraseConfirm: ['', Validators.required],
    },
    { validators: matchValidator('passphrase', 'passphraseConfirm') },
  );

  readonly saved = this.fb.group({ confirmed: [false, Validators.requiredTrue] });

  readonly check = this.fb.group({ w0: ['', Validators.required], w1: ['', Validators.required], w2: ['', Validators.required] });

  checkMatches(): boolean {
    const [a, b, c] = this.positions();
    const { w0, w1, w2 } = this.check.getRawValue();
    const words = this.phrase();
    return sameWord(w0, words[a]) && sameWord(w1, words[b]) && sameWord(w2, words[c]);
  }

  async copyPhrase() {
    await navigator.clipboard.writeText(this.phraseText());
    this.copied.set(true);
  }

  /** Hoja para imprimir, generada en el navegador: la frase no pasa por el servidor. */
  async downloadPhrase() {
    const { displayName, email } = this.account.getRawValue();
    const labels = this.transloco.translateObject('recoverySheet') as RecoverySheetLabels;
    downloadBlob(RECOVERY_SHEET_FILENAME, await recoverySheetPdf(this.phrase(), { displayName: displayName.trim(), email: email.trim() }, labels));
  }

  async submit() {
    if (!this.checkMatches() || this.busy()) return;
    this.busy.set(true);
    this.error.set(null);
    try {
      const { displayName, username, email, password, baseCurrency } = this.account.getRawValue();
      await this.registration.register({
        displayName: displayName.trim(),
        username: normalizeUsername(username ?? '') || undefined,
        email: email.trim(),
        password,
        baseCurrency,
        passphrase: this.decryption.controls.passphrase.value,
        recoveryPhrase: this.phrase(),
      });
      await this.router.navigate(['/inicio']);
    } catch (e) {
      this.error.set(
        e instanceof HttpErrorResponse && e.status === 409
          ? /usuario/i.test(String(e.error?.message ?? '')) ? 'errors.usernameTaken' : 'errors.emailTaken'
          : e instanceof HttpErrorResponse && e.status === 429
            ? 'errors.tooManyAttempts'
            : 'errors.generic',
      );
    } finally {
      this.busy.set(false);
    }
  }
}
