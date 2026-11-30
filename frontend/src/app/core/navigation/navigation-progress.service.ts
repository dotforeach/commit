import { computed, DestroyRef, inject, Injectable, signal } from '@angular/core';
import { NavigationCancel, NavigationEnd, NavigationError, NavigationStart, Router } from '@angular/router';

/** Una navegación que tarda más que esto muestra "Conectando…" (antes, parpadearía). */
export const SLOW_NAVIGATION_MS = 400;
/** Desde aquí se explica que el servidor puede estar despertando (arranque en frío). */
export const LONG_WAIT_MS = 4000;

/**
 * Estado de carga visible de la app: mientras se resuelve la primera pantalla (se recupera la
 * sesión) o una navegación tarda, la app muestra "Conectando…" en vez de un espacio vacío.
 */
@Injectable({ providedIn: 'root' })
export class NavigationProgress {
  /** La primera navegación terminó: ya se sabe si hay sesión. */
  readonly booted = signal(false);
  readonly slow = signal(false);
  /** La espera es larga: probablemente el backend está despertando. */
  readonly longWait = signal(false);
  readonly loading = computed(() => !this.booted() || this.slow());

  private slowTimer?: ReturnType<typeof setTimeout>;
  private longTimer?: ReturnType<typeof setTimeout>;

  constructor() {
    this.startTimers({ slow: false });
    const sub = inject(Router).events.subscribe((e) => {
      if (e instanceof NavigationStart) this.startTimers({ slow: true });
      else if (e instanceof NavigationEnd || e instanceof NavigationCancel || e instanceof NavigationError) {
        this.reset();
        if (e instanceof NavigationEnd) this.booted.set(true);
      }
    });
    inject(DestroyRef).onDestroy(() => {
      sub.unsubscribe();
      this.reset();
    });
  }

  private startTimers({ slow }: { slow: boolean }) {
    this.clearTimers();
    if (slow) this.slowTimer = setTimeout(() => this.slow.set(true), SLOW_NAVIGATION_MS);
    this.longTimer = setTimeout(() => this.longWait.set(true), LONG_WAIT_MS);
  }

  private reset() {
    this.clearTimers();
    this.slow.set(false);
    this.longWait.set(false);
  }

  private clearTimers() {
    clearTimeout(this.slowTimer);
    clearTimeout(this.longTimer);
  }
}
