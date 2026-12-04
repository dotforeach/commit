import { Component, DestroyRef, effect, inject, input, output, signal, untracked } from '@angular/core';
import { MatIconModule } from '@angular/material/icon';

/** Símbolos "cifrados" (mismo ancho en la fuente monoespaciada). */
export const GLYPHS = 'ABCDEF0123456789#$%&*+=<>/?@';
const FRAME_MS = 35;
const TAIL = 4;

/** Duración del revelado según el largo del texto: entre 0,4 y 0,9 s. */
export const revealMs = (text: string) => Math.min(Math.max(text.length * 28, 400), 900);

/**
 * Un cuadro de la animación: las primeras `revealed` letras ya descifradas y el resto, símbolos
 * al azar. Los espacios se mantienen para que la forma del texto se intuya.
 */
export function scrambleFrame(target: string, revealed: number, random: () => number = Math.random): string {
  const chars = [...target];
  return chars
    .map((c, i) => (i < revealed || c === ' ' ? c : GLYPHS[Math.floor(random() * GLYPHS.length)]))
    .join('');
}

const reducedMotion = () => typeof matchMedia === 'function' && matchMedia('(prefers-reduced-motion: reduce)').matches;

/**
 * Texto que "se descifra": empieza como símbolos y se revela de izquierda a derecha. Mientras
 * `done` es falso, una cola de símbolos sigue cambiando (el trabajo continúa). Emite `revealed`
 * cuando el texto quedó completo. Los lectores de pantalla reciben solo el texto final.
 */
@Component({
  selector: 'app-decrypt-text',
  imports: [MatIconModule],
  template: `
    <p class="decrypt" [class.done]="done()" role="status" data-testid="decrypt-text">
      <mat-icon fontSet="material-symbols-outlined" aria-hidden="true">{{ done() ? 'lock_open' : 'lock' }}</mat-icon>
      <span class="sr-only">{{ text() }}</span>
      <span class="cipher" aria-hidden="true">{{ display() }}</span>
    </p>
  `,
  styles: `
    .decrypt {
      display: flex;
      align-items: center;
      gap: 10px;
      margin: 8px 0 4px;
      padding: 10px 14px;
      border-radius: 12px;
      background: var(--mat-sys-surface-container);
      color: var(--mat-sys-on-surface-variant);
      font-family: ui-monospace, 'SF Mono', Menlo, Consolas, monospace;
      font-size: 0.9rem;
      overflow: hidden;
      white-space: nowrap;
      transition: background 300ms, color 300ms;
    }
    .decrypt.done {
      background: color-mix(in srgb, var(--mat-sys-primary) 14%, transparent);
      color: var(--mat-sys-primary);
    }
    mat-icon {
      flex-shrink: 0;
    }
    .cipher {
      overflow: hidden;
      text-overflow: clip;
    }
    .sr-only {
      position: absolute;
      width: 1px;
      height: 1px;
      overflow: hidden;
      clip: rect(0 0 0 0);
      white-space: nowrap;
    }
  `,
})
export class DecryptText {
  readonly text = input.required<string>();
  /** Terminó el trabajo: sin cola de símbolos. */
  readonly done = input(false);
  readonly revealed = output<void>();

  readonly display = signal('');
  private timer: ReturnType<typeof setInterval> | null = null;

  constructor() {
    inject(DestroyRef).onDestroy(() => this.stop());
    effect(() => {
      const text = this.text();
      const done = this.done();
      untracked(() => this.animate(text, done));
    });
  }

  private animate(text: string, done: boolean) {
    this.stop();
    if (reducedMotion()) {
      this.display.set(text);
      queueMicrotask(() => this.revealed.emit());
      return;
    }
    const total = revealMs(text);
    const start = performance.now();
    let emitted = false;
    const tick = () => {
      const progress = Math.min((performance.now() - start) / total, 1);
      const shown = Math.floor(progress * text.length);
      const frame = scrambleFrame(text, shown);
      // Revelado completo: mientras se sigue trabajando, una cola de símbolos sigue cambiando.
      this.display.set(progress < 1 || done ? frame : `${text} ${scrambleFrame('x'.repeat(TAIL), 0)}`);
      if (progress >= 1 && !emitted) {
        emitted = true;
        this.revealed.emit();
        if (done) this.stop();
      }
    };
    tick();
    this.timer = setInterval(tick, FRAME_MS);
  }

  private stop() {
    if (this.timer !== null) clearInterval(this.timer);
    this.timer = null;
  }
}

/** Para esperar a que el texto final termine de revelarse antes de navegar (con tope por si acaso). */
export class RevealGate {
  private resolve: (() => void) | null = null;

  wait(maxMs = 1500): Promise<void> {
    return new Promise((r) => {
      this.resolve = r;
      setTimeout(r, maxMs);
    });
  }

  fire() {
    this.resolve?.();
    this.resolve = null;
  }
}
