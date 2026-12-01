import { DatePipe } from '@angular/common';
import { Component, computed, DestroyRef, effect, ElementRef, inject, signal, untracked, viewChild } from '@angular/core';
import { takeUntilDestroyed, toSignal } from '@angular/core/rxjs-interop';
import { map } from 'rxjs';
import { FormsModule } from '@angular/forms';
import { MatBadgeModule } from '@angular/material/badge';
import { MatButtonModule } from '@angular/material/button';
import { MatIconModule } from '@angular/material/icon';
import { MatSnackBar } from '@angular/material/snack-bar';
import { ActivatedRoute, RouterLink } from '@angular/router';
import { TranslocoDirective, TranslocoService } from '@jsverse/transloco';
import { SessionService } from '../../core/session/session.service';
import { MAX_TEXT } from './message-codec';
import { MessagesService, type ChatMessage } from './messages.service';

/** /mensajes: chat del hogar y privados con cada miembro. /mensajes/:peer abre una conversación. */
@Component({
  selector: 'app-messages-page',
  imports: [DatePipe, FormsModule, RouterLink, TranslocoDirective, MatBadgeModule, MatButtonModule, MatIconModule],
  styles: `
    .wrap { display: grid; grid-template-columns: 280px 1fr; gap: 16px; max-width: 1100px; margin: 0 auto; padding: 16px; height: calc(100dvh - 180px); min-height: 420px; }
    .list, .thread { border: 1px solid var(--mat-sys-outline-variant); border-radius: 16px; overflow: hidden; display: flex; flex-direction: column; background: var(--mat-sys-surface); }
    .list a { display: flex; gap: 12px; align-items: center; padding: 12px 16px; color: inherit; text-decoration: none; border-bottom: 1px solid var(--mat-sys-outline-variant); }
    .list a.active { background: var(--mat-sys-secondary-container); }
    .who { flex: 1; min-width: 0; display: grid; }
    .who small, .meta { color: var(--mat-sys-on-surface-variant); font: var(--mat-sys-body-small); }
    .count { background: var(--mat-sys-error); color: var(--mat-sys-on-error); border-radius: 10px; padding: 0 7px; font: var(--mat-sys-label-small); line-height: 20px; }
    header { display: flex; align-items: center; gap: 8px; padding: 8px 12px; border-bottom: 1px solid var(--mat-sys-outline-variant); }
    header h3 { margin: 0; flex: 1; font: var(--mat-sys-title-medium); }
    .msgs { flex: 1; overflow-y: auto; padding: 12px 16px; display: flex; flex-direction: column; gap: 6px; }
    .bubble { max-width: 75%; padding: 8px 12px; border-radius: 16px; background: var(--mat-sys-surface-container-high); white-space: pre-wrap; overflow-wrap: anywhere; align-self: flex-start; }
    .bubble.mine { align-self: flex-end; background: var(--mat-sys-primary-container); color: var(--mat-sys-on-primary-container); }
    .bubble .meta { display: block; margin-top: 2px; }
    .bubble.mine .meta { color: inherit; opacity: 0.75; }
    .broken { font-style: italic; opacity: 0.7; }
    form { display: flex; gap: 8px; padding: 8px 12px; border-top: 1px solid var(--mat-sys-outline-variant); align-items: flex-end; }
    textarea { flex: 1; resize: none; font: var(--mat-sys-body-large); padding: 10px 12px; border-radius: 20px; border: 1px solid var(--mat-sys-outline); background: var(--mat-sys-surface-container-lowest); color: var(--mat-sys-on-surface); max-height: 140px; }
    .empty { margin: auto; text-align: center; color: var(--mat-sys-on-surface-variant); padding: 24px; }
    .lock { display: flex; gap: 6px; align-items: center; padding: 8px 16px; color: var(--mat-sys-on-surface-variant); font: var(--mat-sys-body-small); }
    @media (max-width: 760px) {
      .wrap { grid-template-columns: 1fr; padding: 8px; height: calc(100dvh - 200px); }
      .wrap.has-peer .list, .wrap:not(.has-peer) .thread { display: none; }
    }
  `,
  template: `
    <ng-container *transloco="let t; prefix: 'messages'">
      <div class="wrap" [class.has-peer]="!!peer()">
        <nav class="list" [attr.aria-label]="t('title')">
          <a routerLink="/mensajes/household" [class.active]="peer() === 'household'" data-conversation="household">
            <mat-icon fontSet="material-symbols-outlined" aria-hidden="true">groups</mat-icon>
            <span class="who"><span>{{ t('household') }}</span><small>{{ t('householdHelp') }}</small></span>
            @if (svc.unread().household > 0) { <span class="count">{{ svc.unread().household }}</span> }
          </a>
          @for (m of others(); track m.userId) {
            <a [routerLink]="['/mensajes', m.userId]" [class.active]="peer() === m.userId" [attr.data-conversation]="m.displayName">
              <mat-icon fontSet="material-symbols-outlined" aria-hidden="true">person</mat-icon>
              <span class="who"><span>{{ m.displayName }}</span><small>{{ m.username ? '@' + m.username : t('private') }}</small></span>
              @if (svc.unread().direct[m.userId]; as n) { <span class="count">{{ n }}</span> }
            </a>
          } @empty {
            <p class="empty">{{ t('alone') }} <a routerLink="/hogar">{{ t('invite') }}</a></p>
          }
          <p class="lock"><mat-icon fontSet="material-symbols-outlined" aria-hidden="true" style="font-size: 18px; width: 18px; height: 18px">lock</mat-icon>{{ t('e2e') }}</p>
        </nav>

        <section class="thread" [attr.aria-label]="title()">
          @if (peer()) {
            <header>
              <a mat-icon-button routerLink="/mensajes" [attr.aria-label]="t('back')"><mat-icon fontSet="material-symbols-outlined">arrow_back</mat-icon></a>
              <h3>{{ title() }}</h3>
              <span class="meta">{{ peer() === 'household' ? t('householdHelp') : t('privateHelp') }}</span>
            </header>
            <div class="msgs" #scroller data-testid="messages-list" role="log" aria-live="polite">
              @if (hasMore()) { <button mat-button (click)="loadOlder()" style="align-self: center">{{ t('older') }}</button> }
              @for (m of messages(); track m.id) {
                <div class="bubble" [class.mine]="m.mine" [attr.data-message]="m.text">
                  @if (!m.mine && peer() === 'household') { <span class="meta">{{ nameOf(m.senderId) }}</span> }
                  @if (m.text !== null) { {{ m.text }} } @else { <span class="broken">{{ t('cannotOpen') }}</span> }
                  <span class="meta">{{ m.createdAt | date: 'd/M HH:mm' }}</span>
                </div>
              } @empty {
                <p class="empty">{{ t('empty') }}</p>
              }
            </div>
            <form (ngSubmit)="send()">
              <textarea rows="1" name="draft" [(ngModel)]="draft" [maxlength]="max" [placeholder]="t('placeholder')" [attr.aria-label]="t('placeholder')" (keydown.enter)="onEnter($event)" data-testid="message-input"></textarea>
              <button mat-flat-button type="submit" [disabled]="!draft.trim() || sending()" data-testid="message-send">{{ t('send') }}</button>
            </form>
          } @else {
            <p class="empty">{{ t('pick') }}</p>
          }
        </section>
      </div>
    </ng-container>
  `,
})
export class MessagesPage {
  readonly peer = toSignal(inject(ActivatedRoute).paramMap.pipe(map((p) => p.get('peer') ?? undefined)));
  readonly svc = inject(MessagesService);
  private readonly session = inject(SessionService);
  private readonly snack = inject(MatSnackBar);
  private readonly transloco = inject(TranslocoService);
  private readonly scroller = viewChild<ElementRef<HTMLElement>>('scroller');

  readonly max = MAX_TEXT;
  readonly messages = signal<ChatMessage[]>([]);
  readonly hasMore = signal(false);
  readonly sending = signal(false);
  draft = '';

  private readonly myId = computed(() => this.session.me()?.user.id);
  readonly others = computed(() => this.svc.members().filter((m) => m.status === 'ACTIVE' && m.userId !== this.myId()));
  readonly title = computed(() => {
    const p = this.peer();
    if (!p) return '';
    return p === 'household' ? this.transloco.translate('messages.household') : this.nameOf(p);
  });

  constructor() {
    this.svc.start();
    void this.svc.loadMembers();
    effect(() => {
      const p = this.peer();
      untracked(() => void this.openConversation(p));
    });
    this.svc.incoming.pipe(takeUntilDestroyed(inject(DestroyRef))).subscribe((m) => {
      if (m.conversation !== this.peer() || this.messages().some((x) => x.id === m.id)) return;
      this.messages.update((list) => [...list, m]);
      void this.svc.markRead(m.conversation).catch(() => undefined);
      this.scrollToEnd();
    });
    inject(DestroyRef).onDestroy(() => this.svc.open.set(null));
  }

  nameOf(userId: string): string {
    return this.svc.members().find((m) => m.userId === userId)?.displayName ?? this.transloco.translate('messages.someone');
  }

  private async openConversation(p: string | undefined) {
    this.svc.open.set(p ?? null);
    this.messages.set([]);
    this.hasMore.set(false);
    if (!p) return;
    try {
      const items = await this.svc.history(p);
      if (this.peer() !== p) return;
      this.messages.set(items);
      this.hasMore.set(items.length === 50);
      this.scrollToEnd();
      await this.svc.markRead(p);
    } catch {
      this.snack.open(this.transloco.translate('messages.error'), undefined, { duration: 4000 });
    }
  }

  async loadOlder() {
    const p = this.peer();
    const first = this.messages()[0];
    if (!p || !first) return;
    const older = await this.svc.history(p, first.createdAt);
    this.messages.update((list) => [...older, ...list]);
    this.hasMore.set(older.length === 50);
  }

  onEnter(e: Event) {
    const k = e as KeyboardEvent;
    if (k.shiftKey || k.isComposing) return;
    k.preventDefault();
    void this.send();
  }

  async send() {
    const p = this.peer();
    if (!p || !this.draft.trim() || this.sending()) return;
    this.sending.set(true);
    try {
      const m = await this.svc.send(p, this.draft);
      this.draft = '';
      if (!this.messages().some((x) => x.id === m.id)) this.messages.update((list) => [...list, m]);
      this.scrollToEnd();
    } catch {
      this.snack.open(this.transloco.translate('messages.error'), undefined, { duration: 4000 });
    } finally {
      this.sending.set(false);
    }
  }

  private scrollToEnd() {
    setTimeout(() => {
      const el = this.scroller()?.nativeElement;
      if (el) el.scrollTop = el.scrollHeight;
    });
  }
}
