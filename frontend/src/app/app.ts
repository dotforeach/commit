import { Component, computed, effect, inject, isDevMode, signal, untracked } from '@angular/core';
import { toSignal } from '@angular/core/rxjs-interop';
import { filter, map } from 'rxjs';
import { MatButtonModule } from '@angular/material/button';
import { MatIconModule } from '@angular/material/icon';
import { MatToolbarModule } from '@angular/material/toolbar';
import { NavigationEnd, Router, RouterLink, RouterLinkActive, RouterOutlet } from '@angular/router';
import { TranslocoDirective } from '@jsverse/transloco';
import { AccountService } from './core/auth/account.service';
import { AuthService } from './core/auth/auth.service';
import { SessionService } from './core/session/session.service';
import { AutoLockService } from './core/crypto/auto-lock.service';
import { KeyVaultService } from './core/crypto/key-vault.service';
import { APP_VERSION } from './core/version';
import { ThemeService } from './core/theme/theme.service';
import { OfflineCacheService } from './core/offline/offline-cache.service';
import { MessagesLink } from './features/messages/messages-link';
import { NotificationsBell } from './features/notifications/notifications-bell';
import { BackendWake } from './core/net/wake-retry.interceptor';
import { AppUpdateService } from './core/update/app-update.service';
import { NavigationProgress } from './core/navigation/navigation-progress.service';
import { randomTip } from './features/learn/tips';
import { BusinessService } from './features/business/business.service';

interface NavItem {
  path: string;
  label: string;
  icon: string;
  primary: boolean;
  /** Solo en el panel "Más" del celular (en escritorio se llega desde Inicio y Deudas). */
  mobileOnly?: boolean;
  /** Solo cuando la persona activó Negocio (plan Emprendedor). */
  business?: boolean;
}

const NAV: NavItem[] = [
  { path: '/inicio', label: 'nav.home', icon: 'home', primary: true },
  { path: '/progreso', label: 'nav.progress', icon: 'insights', primary: false },
  { path: '/movimientos', label: 'nav.transactions', icon: 'swap_horiz', primary: true },
  { path: '/presupuesto', label: 'nav.budget', icon: 'pie_chart', primary: true },
  { path: '/recurrentes', label: 'nav.recurring', icon: 'event_repeat', primary: false },
  { path: '/deudas', label: 'nav.debts', icon: 'credit_card', primary: true },
  { path: '/ahorro', label: 'nav.savings', icon: 'savings', primary: false },
  { path: '/negocio', label: 'nav.business', icon: 'request_quote', primary: false, business: true },
  { path: '/cuentas', label: 'nav.accounts', icon: 'account_balance_wallet', primary: false },
  { path: '/plan', label: 'nav.plan', icon: 'auto_awesome', primary: false, mobileOnly: true },
  { path: '/asistente', label: 'nav.assistant', icon: 'auto_awesome', primary: false, mobileOnly: true },
  { path: '/por-revisar', label: 'nav.review', icon: 'receipt_long', primary: false, mobileOnly: true },
  { path: '/herramientas', label: 'nav.tools', icon: 'calculate', primary: false, mobileOnly: true },
  { path: '/fintech', label: 'nav.fintech', icon: 'rocket_launch', primary: false, mobileOnly: true },
];

@Component({
  host: { '(document:keydown.escape)': 'moreOpen.set(false)' },
  imports: [RouterOutlet, RouterLink, RouterLinkActive, MatToolbarModule, MatButtonModule, MatIconModule, NotificationsBell, MessagesLink, TranslocoDirective],
  selector: 'app-root',
  styleUrl: './app.scss',
  templateUrl: './app.html',
})
export class App {
  readonly vault = inject(KeyVaultService);
  private readonly router = inject(Router);
  /** Se instancia con la app: vigila la inactividad. */
  protected readonly autoLock = inject(AutoLockService);
  readonly cache = inject(OfflineCacheService);
  protected readonly auth = inject(AuthService);
  protected readonly theme = inject(ThemeService);
  protected readonly session = inject(SessionService);
  private readonly account = inject(AccountService);
  protected readonly resent = signal(false);
  protected readonly version = APP_VERSION;
  protected readonly devMode = isDevMode();

  /** Secciones: las principales van fijas en la barra inferior del celular; el resto, en "Más". */
  private readonly business = inject(BusinessService);
  private readonly navVisible = computed(() => NAV.filter((i) => !i.business || this.business.enabled()));
  protected readonly navPrimary = NAV.filter((i) => i.primary);
  protected readonly navSecondary = computed(() => this.navVisible().filter((i) => !i.primary));
  protected readonly navDesktop = computed(() => this.navVisible().filter((i) => !i.mobileOnly));
  private readonly url = toSignal(inject(Router).events.pipe(filter((e) => e instanceof NavigationEnd), map((e) => e.urlAfterRedirects)), { initialValue: '' });
  protected readonly moreOpen = signal(false);
  protected readonly inSecondary = computed(() => this.navSecondary().some((i) => this.url().startsWith(i.path)));

  /** Carga visible ("Conectando…") mientras se recupera la sesión o una navegación tarda. */
  protected readonly progress = inject(NavigationProgress);
  protected readonly wake = inject(BackendWake);
  /** Un consejo para la espera (cambia en cada carga de la app). */
  protected readonly tip = randomTip();

  constructor() {
    inject(AppUpdateService).start();
    // Al desbloquear, saber si activó Negocio (para mostrar su sección). Sin red o sin plan, la app sigue igual.
    effect(() => {
      if (this.vault.isUnlocked()) untracked(() => void this.business.ensureLoaded().catch(() => undefined));
    });
  }

  async resendVerification() {
    await this.account.resendVerification().catch(() => null);
    this.resent.set(true);
  }

  async lock() {
    await this.vault.lock();
    await this.router.navigate(['/desbloquear']);
  }
}
