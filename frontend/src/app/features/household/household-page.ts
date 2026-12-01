import { Component, computed, DestroyRef, inject, signal, type OnInit } from '@angular/core';
import { takeUntilDestroyed } from '@angular/core/rxjs-interop';
import { RouterLink } from '@angular/router';
import { debounceTime, distinctUntilChanged } from 'rxjs';
import { FormBuilder, ReactiveFormsModule, Validators } from '@angular/forms';
import { MatAutocompleteModule } from '@angular/material/autocomplete';
import { MatButtonModule } from '@angular/material/button';
import { MatCardModule } from '@angular/material/card';
import { MatDialog } from '@angular/material/dialog';
import { MatFormFieldModule } from '@angular/material/form-field';
import { MatIconModule } from '@angular/material/icon';
import { MatInputModule } from '@angular/material/input';
import { MatSelectModule } from '@angular/material/select';
import { MatSnackBar } from '@angular/material/snack-bar';
import { TranslocoDirective, TranslocoService } from '@jsverse/transloco';
import { KeyVaultService } from '../../core/crypto/key-vault.service';
import { HouseholdContextService } from '../../core/households/household-context.service';
import { SessionService } from '../../core/session/session.service';
import { confirmDialog } from '../../shared/confirm-dialog/confirm-dialog';
import { HouseholdService, parseInvitee, type Invitation, type Member, type MyInvitation, type UserSuggestion } from './household.service';

@Component({
  selector: 'app-household-page',
  imports: [ReactiveFormsModule, RouterLink, MatAutocompleteModule, TranslocoDirective, MatButtonModule, MatCardModule, MatFormFieldModule, MatIconModule, MatInputModule, MatSelectModule],
  templateUrl: './household-page.html',
  styleUrl: './household-page.scss',
})
export class HouseholdPage implements OnInit {
  private readonly service = inject(HouseholdService);
  readonly hh = inject(HouseholdContextService);
  private readonly session = inject(SessionService);
  private readonly vault = inject(KeyVaultService);
  private readonly dialog = inject(MatDialog);
  private readonly snack = inject(MatSnackBar);
  private readonly transloco = inject(TranslocoService);

  readonly members = signal<Member[]>([]);
  readonly invitations = signal<Invitation[]>([]);
  readonly names = signal<Map<string, string>>(new Map());
  readonly link = signal<string | null>(null);
  readonly myFingerprint = signal<string | null>(null);
  readonly busy = signal(false);
  readonly suggestions = signal<UserSuggestion[]>([]);
  readonly mine = signal<MyInvitation[]>([]);
  private readonly destroyRef = inject(DestroyRef);

  readonly isAdmin = computed(() => ['OWNER', 'ADMIN'].includes(this.hh.household()?.role ?? ''));
  readonly myId = computed(() => this.session.me()?.user.id);
  readonly others = computed(() => this.hh.households().filter((h) => h.id !== this.hh.householdId()));

  /** Email o @usuario: con @usuario la persona recibe el aviso en la app (sin link). */
  readonly form = inject(FormBuilder).nonNullable.group({
    who: ['', [Validators.required, (c: { value: string }) => (c.value && !parseInvitee(c.value) ? { invitee: true } : null)]],
    role: ['MEMBER'],
  });

  async ngOnInit() {
    this.form.controls.who.valueChanges.pipe(debounceTime(200), distinctUntilChanged(), takeUntilDestroyed(this.destroyRef)).subscribe(async (q) => {
      try {
        this.suggestions.set(this.isAdmin() ? await this.service.search(q) : []);
      } catch {
        this.suggestions.set([]);
      }
    });
    this.myFingerprint.set(await this.vault.myFingerprint());
    await this.refresh();
  }

  private async refresh() {
    this.members.set(await this.service.members());
    this.invitations.set(this.isAdmin() ? await this.service.invitations() : []);
    this.mine.set(await this.service.myInvitations().catch(() => []));
    this.names.set(await this.service.householdNames());
  }

  private t(key: string, p?: object) {
    return this.transloco.translate(`household.${key}`, p);
  }

  async invite() {
    const { who, role } = this.form.getRawValue();
    const target = parseInvitee(who);
    if (!target) return;
    await this.run(async () => {
      const link = await this.service.invite(target, role);
      // Por @usuario la persona ve la invitación en su app: no hace falta compartir el link
      this.link.set('email' in target ? link : null);
      if ('username' in target) this.snack.open(this.t('sentTo', { username: target.username }), undefined, { duration: 4000 });
      this.form.reset({ who: '', role: 'MEMBER' });
      this.suggestions.set([]);
    });
  }

  async acceptMine(i: MyInvitation) {
    await this.run(() => this.service.acceptMine(i.id), 'acceptedMine');
  }

  async declineMine(i: MyInvitation) {
    await this.run(() => this.service.declineMine(i.id));
  }

  async copyLink() {
    const l = this.link();
    if (l) await navigator.clipboard.writeText(l);
    this.snack.open(this.t('copied'), undefined, { duration: 2000 });
  }

  async revoke(i: Invitation) {
    await this.run(async () => {
      await this.service.revoke(i.id);
      this.invitations.set(await this.service.invitations());
    });
  }

  /** Antes de dar acceso, se confirma que la huella coincide con la que ve la otra persona. */
  async grant(m: Member) {
    const ok = await confirmDialog(this.dialog, {
      title: this.t('grantDialog.title', { name: m.displayName }),
      message: this.t('grantDialog.message', { fingerprint: m.fingerprint }),
      confirm: this.t('grantDialog.confirm'),
      cancel: this.t('cancel'),
    });
    if (ok) await this.run(() => this.service.grant(m), 'granted');
  }

  async setRole(m: Member, role: string) {
    await this.run(() => this.service.setRole(m, role), 'roleChanged');
  }

  async remove(m: Member) {
    const ok = await confirmDialog(this.dialog, {
      title: this.t('removeDialog.title'),
      message: this.t('removeDialog.message', { name: m.displayName }),
      confirm: this.t('removeDialog.confirm'),
      cancel: this.t('cancel'),
      destructive: true,
    });
    if (ok) await this.run(() => this.service.remove(m), 'removed');
  }

  async leave() {
    const ok = await confirmDialog(this.dialog, { title: this.t('leaveDialog.title'), message: this.t('leaveDialog.message'), confirm: this.t('leaveDialog.confirm'), cancel: this.t('cancel'), destructive: true });
    if (ok) await this.run(() => this.service.leave(), 'left');
  }

  async switchTo(id: string) {
    await this.run(() => this.service.switchTo(id), 'switched');
  }

  private async run(fn: () => Promise<unknown>, okKey?: string) {
    this.busy.set(true);
    try {
      await fn();
      if (okKey) this.snack.open(this.t(okKey), undefined, { duration: 3000 });
      await this.refresh();
    } catch {
      this.snack.open(this.t('error'), undefined, { duration: 5000 });
    } finally {
      this.busy.set(false);
    }
  }
}
