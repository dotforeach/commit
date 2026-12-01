import { Component, inject } from '@angular/core';
import { MatBadgeModule } from '@angular/material/badge';
import { MatButtonModule } from '@angular/material/button';
import { MatIconModule } from '@angular/material/icon';
import { RouterLink } from '@angular/router';
import { TranslocoDirective } from '@jsverse/transloco';
import { MessagesService } from './messages.service';

/** Botón de Mensajes en la barra superior, con los no leídos. Arranca el canal en vivo. */
@Component({
  selector: 'app-messages-link',
  imports: [RouterLink, TranslocoDirective, MatBadgeModule, MatButtonModule, MatIconModule],
  template: `
    <a mat-icon-button routerLink="/mensajes" *transloco="let t" [attr.aria-label]="t('messages.navLabel', { count: svc.unread().total })" [attr.title]="t('messages.title')" data-testid="nav-messages">
      <mat-icon fontSet="material-symbols-outlined" [matBadge]="svc.unread().total || null" matBadgeSize="small" matBadgeColor="warn" aria-hidden="false">chat</mat-icon>
    </a>
  `,
})
export class MessagesLink {
  readonly svc = inject(MessagesService);

  constructor() {
    this.svc.start();
  }
}
