// Claves y consumo del asistente en este navegador: cifrados con la clave del hogar (solo se abren
// con la app desbloqueada) y dentro de la caché local, que se vacía al cerrar sesión. Nunca llegan
// al servidor de Commit.
import { Injectable, inject } from '@angular/core';
import { decryptPayload, encryptPayload, payloadAad } from '../../core/crypto/aead';
import { KeyVaultService } from '../../core/crypto/key-vault.service';
import { OfflineCacheService } from '../../core/offline/offline-cache.service';
import { SessionService } from '../../core/session/session.service';
import { PROVIDERS, type AiProvider, type AiRound } from './ai-chat';

/** Subir este número obliga a aceptar el aviso de nuevo (cuando cambie lo que se envía o guarda). */
export const AI_CONSENT_VERSION = 3;

export interface AiSettings {
  provider: AiProvider;
  keys: Partial<Record<AiProvider, string>>;
  models: Partial<Record<AiProvider, string>>;
  /** Solo OpenRouter: exigir proveedores con retención cero y sin recolección de datos. */
  zeroRetention: boolean;
  /** Deja que la IA consulte y prepare documentos de Negocio. */
  business: boolean;
  consentVersion: number;
  consentAt: string;
}

export const defaultSettings = (): AiSettings => ({ provider: 'claude', keys: {}, models: {}, zeroRetention: true, business: false, consentVersion: 0, consentAt: '' });
export const modelOf = (s: AiSettings, p: AiProvider = s.provider) => s.models[p] ?? PROVIDERS[p].defaultModel;
export const accepted = (s: AiSettings) => s.consentVersion >= AI_CONSENT_VERSION;
export const ready = (s: AiSettings) => accepted(s) && !!s.keys[s.provider] && !!modelOf(s);

export interface AiUsageEntry {
  at: string;
  question: string;
  model: string;
  rounds: AiRound[];
  failed: boolean;
  photo: boolean;
}
export const MAX_USAGE_ENTRIES = 100;

@Injectable({ providedIn: 'root' })
export class AssistantStore {
  private readonly cache = inject(OfflineCacheService);
  private readonly vault = inject(KeyVaultService);
  private readonly session = inject(SessionService);

  /** Siempre con el mismo hogar (el personal), para no pedir la clave de IA al cambiar de hogar. */
  private slot(name: string) {
    const me = this.session.me();
    const home = me?.households.find((h) => h.isPersonal && h.status === 'ACTIVE') ?? me?.households.find((h) => h.status === 'ACTIVE');
    if (!me || !home) throw new Error('No hay un hogar activo');
    return { key: `ai:${me.user.id}:${name}`, id: me.user.id, home };
  }

  async read<T>(name: 'settings' | 'usage'): Promise<T | null> {
    try {
      const { key, id, home } = this.slot(name);
      const row = await this.cache.read<{ blob: Uint8Array; keyVersion: number }>(key);
      if (!row) return null;
      return await decryptPayload<T>(row.blob, this.vault.householdKey(home.id, row.keyVersion), payloadAad(`ai_${name}`, id, home.id, row.keyVersion));
    } catch {
      return null;
    }
  }

  async write(name: 'settings' | 'usage', value: unknown): Promise<void> {
    const { key, id, home } = this.slot(name);
    const keyVersion = home.currentKeyVersion;
    const blob = await encryptPayload(value, this.vault.householdKey(home.id, keyVersion), payloadAad(`ai_${name}`, id, home.id, keyVersion));
    await this.cache.write(key, { blob, keyVersion });
  }
}
