import { HttpClient } from '@angular/common/http';
import { computed, effect, inject, Injectable, signal, untracked } from '@angular/core';
import { firstValueFrom } from 'rxjs';
import { AuthService } from '../../core/auth/auth.service';
import { fromBase64, toBase64 } from '../../core/crypto/sodium';
import { KeyVaultService } from '../../core/crypto/key-vault.service';
import { SessionService } from '../../core/session/session.service';

const STORAGE_KEY = 'commit.learning.v1';

/** Lo que se guarda (en el dispositivo y, sellado, en la cuenta). */
export interface LearningState {
  v: 1;
  /** Slugs de los artículos completados (con su quiz aprobado). */
  completed: string[];
}

/** Une dos progresos: el progreso solo crece, así que la unión nunca pierde nada. */
export function mergeProgress(a: Iterable<string>, b: Iterable<string>): Set<string> {
  return new Set([...a, ...b]);
}

export function parseState(json: string | null): Set<string> {
  if (!json) return new Set();
  try {
    const state = JSON.parse(json) as Partial<LearningState>;
    return new Set(Array.isArray(state.completed) ? state.completed.filter((s) => typeof s === 'string') : []);
  } catch {
    return new Set();
  }
}

export const serializeState = (completed: Set<string>): string => JSON.stringify({ v: 1, completed: [...completed].sort() } satisfies LearningState);

/**
 * Progreso de Aprende. Siempre se guarda en el dispositivo (funciona sin cuenta). Con la sesión
 * iniciada y las claves desbloqueadas, además se sincroniza con la cuenta SELLADO con la clave
 * pública de la persona: el servidor no sabe qué artículos completó.
 *
 * Si se completa un artículo con las claves cerradas, queda en el dispositivo y se sube al
 * desbloquear: la unión nunca pierde nada.
 */
@Injectable({ providedIn: 'root' })
export class LearningProgress {
  private readonly http = inject(HttpClient);
  private readonly auth = inject(AuthService);
  private readonly vault = inject(KeyVaultService);
  private readonly session = inject(SessionService);

  private readonly completedSet = signal<Set<string>>(parseState(readLocal()));
  readonly completed = this.completedSet.asReadonly();
  readonly count = computed(() => this.completedSet().size);

  constructor() {
    void this.restoreKeys();
    // Al desbloquear (o al completar algo con la sesión abierta), sincronizar con la cuenta
    effect(() => {
      if (this.vault.isUnlocked()) untracked(() => void this.sync().catch(() => undefined));
    });
    // Al cerrar sesión, el progreso de esa persona no queda en el dispositivo (compartido)
    let wasAuthenticated = this.auth.isAuthenticated();
    effect(() => {
      const now = this.auth.isAuthenticated();
      if (wasAuthenticated && !now) untracked(() => this.forgetLocal());
      wasAuthenticated = now;
    });
  }

  /**
   * Aprende es pública y no pasa por el desbloqueo: tras recargar (F5) una página de Aprende,
   * reabre las claves de esta pestaña si ya estaba desbloqueada (sin pedir la clave), como hace
   * el resto de la app. Para un visitante no hace nada.
   */
  private async restoreKeys() {
    if (this.vault.isUnlocked() || !this.auth.mightHaveSession()) return;
    try {
      if (!(await this.auth.ensureSession())) return;
      await this.vault.tryRestore(this.session.me() ?? (await this.session.load()));
    } catch {
      // sin red o sin claves guardadas en la pestaña: se sincroniza al desbloquear
    }
  }

  isCompleted(slug: string) {
    return this.completedSet().has(slug);
  }

  async complete(slug: string): Promise<void> {
    if (this.isCompleted(slug)) return;
    this.store(mergeProgress(this.completedSet(), [slug]));
    if (this.vault.isUnlocked()) await this.sync().catch(() => undefined);
  }

  /** Une lo local con lo guardado en la cuenta y, si hay algo nuevo, lo vuelve a sellar y subir. */
  async sync(): Promise<void> {
    const remote = await firstValueFrom(this.http.get<{ sealed: string | null }>('/api/me/learning'));
    const remoteSet = remote.sealed ? parseState(new TextDecoder().decode(await this.vault.openSealed(await fromBase64(remote.sealed)))) : new Set<string>();
    const merged = mergeProgress(this.completedSet(), remoteSet);
    this.store(merged);
    if (merged.size !== remoteSet.size) {
      const sealed = await this.vault.sealForMe(new TextEncoder().encode(serializeState(merged)));
      await firstValueFrom(this.http.put('/api/me/learning', { sealed: await toBase64(sealed) }));
    }
  }

  private store(completed: Set<string>) {
    this.completedSet.set(completed);
    try {
      localStorage.setItem(STORAGE_KEY, serializeState(completed));
    } catch {
      // almacenamiento bloqueado: queda en memoria por esta visita
    }
  }

  private forgetLocal() {
    this.completedSet.set(new Set());
    try {
      localStorage.removeItem(STORAGE_KEY);
    } catch {
      // nada que borrar
    }
  }
}

function readLocal(): string | null {
  try {
    return localStorage.getItem(STORAGE_KEY);
  } catch {
    return null;
  }
}
