import { DOCUMENT } from '@angular/common';
import { computed, inject, Injectable, signal } from '@angular/core';

/** Evento de Chrome/Android para instalar la PWA (no está en los tipos de TypeScript). */
interface InstallPromptEvent extends Event {
  prompt(): Promise<void>;
  userChoice: Promise<{ outcome: 'accepted' | 'dismissed' }>;
}
type InstallWindow = Window & { __commitInstallPrompt?: InstallPromptEvent };

const DISMISSED_KEY = 'commit.install.dismissed';

/** iPhone o iPad (incluido iPadOS, que se presenta como Mac con pantalla táctil). */
export function isIosDevice(nav: Pick<Navigator, 'userAgent' | 'maxTouchPoints'>): boolean {
  return /iPhone|iPad|iPod/i.test(nav.userAgent) || (/Macintosh/i.test(nav.userAgent) && nav.maxTouchPoints > 1);
}

/**
 * Instalar Commit en el celular o la computadora (PWA).
 *  - Chrome/Android/escritorio: abre la ventana de instalación del navegador.
 *  - iPhone/iPad: no existe esa ventana; se explican los pasos (Compartir → Agregar a inicio).
 *  - Ya instalada (abierta como app): no se ofrece.
 */
@Injectable({ providedIn: 'root' })
export class InstallService {
  private readonly win = inject(DOCUMENT).defaultView as InstallWindow;
  private readonly prompt = signal<InstallPromptEvent | null>(this.win.__commitInstallPrompt ?? null);
  readonly installed = signal(this.win.matchMedia?.('(display-mode: standalone)').matches || (this.win.navigator as { standalone?: boolean }).standalone === true);
  readonly ios = isIosDevice(this.win.navigator);
  /** Cómo se puede instalar aquí (null = no se puede o ya está instalada). */
  readonly mode = computed<'prompt' | 'ios' | null>(() => {
    if (this.installed()) return null;
    if (this.prompt()) return 'prompt';
    return this.ios ? 'ios' : null;
  });
  readonly dismissed = signal(readDismissed());

  constructor() {
    const capture = () => this.prompt.set(this.win.__commitInstallPrompt ?? null);
    this.win.addEventListener('commit-install-available', capture);
    this.win.addEventListener('appinstalled', () => {
      this.installed.set(true);
      this.prompt.set(null);
    });
  }

  /** Abre la ventana de instalación del navegador. Devuelve si la persona aceptó. */
  async install(): Promise<boolean> {
    const event = this.prompt();
    if (!event) return false;
    await event.prompt();
    const { outcome } = await event.userChoice;
    this.prompt.set(null); // el navegador permite usarlo una sola vez
    this.win.__commitInstallPrompt = undefined;
    if (outcome === 'accepted') this.installed.set(true);
    return outcome === 'accepted';
  }

  /** "No, gracias" en la tarjeta de Inicio: no vuelve a aparecer ahí (sí en Ajustes). */
  dismiss() {
    this.dismissed.set(true);
    try {
      localStorage.setItem(DISMISSED_KEY, '1');
    } catch {
      // sin almacenamiento: solo por esta visita
    }
  }
}

function readDismissed(): boolean {
  try {
    return localStorage.getItem(DISMISSED_KEY) === '1';
  } catch {
    return false;
  }
}
