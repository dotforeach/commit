import { HttpClient, HttpErrorResponse } from '@angular/common/http';
import { Injectable, computed, inject } from '@angular/core';
import { firstValueFrom } from 'rxjs';
import { SessionService } from '../session/session.service';
import type { MeResponse } from '../api/api.types';
import { KeyVaultService, recipientFromMember, type MemberKeysDto } from './key-vault.service';

export type PqStatus = 'none' | 'partial' | 'complete';

/** Hogares en los que me toca rotar: administro, la versión actual no es solo poscuántica. */
export function householdsToCheck(me: MeResponse): MeResponse['households'] {
  return me.households.filter((h) => h.status === 'ACTIVE' && (h.role === 'OWNER' || h.role === 'ADMIN') && !h.currentKeyPqOnly);
}

/** Se rota cuando TODOS los miembros activos completaron la migración. */
export function readyToRotate(members: Pick<MemberKeysDto, 'status' | 'pqComplete'>[]): boolean {
  const active = members.filter((m) => m.status === 'ACTIVE');
  return active.length > 0 && active.every((m) => m.pqComplete);
}

/**
 * Migración poscuántica de una cuenta existente, en tres pasos:
 * 1) al desbloquear con la clave de descifrado: publicar la clave X-Wing (firmada) con su semilla
 *    sellada con esa clave (la bóveda deja el pedido armado);
 * 2) volver a envolver, para mí, las claves de hogar que ya tengo, en formato poscuántico;
 * 3) sellar la semilla también con la frase (lo pide un aviso: PqRecoveryBanner). Recién ahí el
 *    servidor borra los envoltorios X25519.
 * Después, quien administra un hogar lo rota cuando todos sus miembros completaron: lo nuevo
 * queda cifrado con una clave que nunca estuvo envuelta solo con X25519.
 * Si algo falla no se interrumpe el desbloqueo: se reintenta la próxima vez.
 */
@Injectable({ providedIn: 'root' })
export class PqMigrationService {
  private readonly http = inject(HttpClient);
  private readonly session = inject(SessionService);
  private readonly vault = inject(KeyVaultService);

  readonly status = computed<PqStatus>(() => {
    const keys = this.session.me()?.keys;
    if (!keys?.pqPublicKey) return 'none';
    return keys.pqRecoveryEncryptedSeed ? 'complete' : 'partial';
  });

  /** Pasos 1 y 2. Idempotente: si no hay nada pendiente, no hace pedidos. */
  async run(): Promise<void> {
    try {
      const enrollment = this.vault.takePendingEnrollment();
      const me = enrollment ? await this.session.updateKeys(enrollment) : (this.session.me() ?? (await this.session.load()));
      const items = await this.vault.ownRewraps(me);
      if (items.length > 0) {
        await firstValueFrom(this.http.put('/api/me/member-keys', { items }));
        await this.session.load();
      }
      await this.rotateIfReady();
    } catch (e) {
      console.warn('Migración poscuántica pendiente; se reintenta al próximo desbloqueo', e);
    }
  }

  /** Rota los hogares que administro en los que todos ya completaron la migración. */
  private async rotateIfReady(): Promise<void> {
    const me = this.session.me();
    if (!me?.keys.pqRecoveryEncryptedSeed) return;
    let rotated = false;
    for (const h of householdsToCheck(me)) {
      const { items } = await firstValueFrom(this.http.get<{ items: MemberKeysDto[] }>(`/api/households/${h.id}/members`));
      if (!readyToRotate(items)) continue;
      const active = items.filter((m) => m.status === 'ACTIVE');
      const body = await this.vault.rotationFor(h.id, h.currentKeyVersion + 1, await Promise.all(active.map(recipientFromMember)));
      try {
        await firstValueFrom(this.http.post(`/api/households/${h.id}/keys/rotate`, body));
        rotated = true;
      } catch (e) {
        // Otra persona administradora ya rotó: no pasa nada
        if (!(e instanceof HttpErrorResponse && e.status === 409)) throw e;
      }
    }
    if (rotated) {
      await this.vault.reloadHouseholdKeys(await this.session.load());
      this.vault.resetData();
    }
  }

  /** Paso 3: con la frase verificada, sella la semilla y completa la migración. */
  async completeWithPhrase(phrase: string[]): Promise<void> {
    const me = this.session.me() ?? (await this.session.load());
    await this.session.updateKeys(await this.vault.buildPqRecoverySeal(me, phrase));
    // Por si quedó alguna clave de hogar sin el formato nuevo (p. ej. un hogar recibido después).
    await this.run();
  }
}
