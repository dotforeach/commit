import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { firstValueFrom } from 'rxjs';
import type { HouseholdPayload } from '../../core/api/api.types';
import { decryptPayload, payloadAad } from '../../core/crypto/aead';
import { keyFingerprint } from '../../core/crypto/fingerprint';
import { KeyVaultService, type WrapRecipient } from '../../core/crypto/key-vault.service';
import { fromBase64 } from '../../core/crypto/sodium';
import { HouseholdContextService } from '../../core/households/household-context.service';
import { SessionService } from '../../core/session/session.service';

export interface Member {
  userId: string;
  email: string;
  username: string | null;
  displayName: string;
  role: 'OWNER' | 'ADMIN' | 'MEMBER' | 'VIEWER';
  status: 'PENDING_KEY' | 'ACTIVE';
  publicKey: string | null;
  signingPublicKey: string | null;
  userKeyVersion: number | null;
  /** Clave X-Wing (poscuántica), firmada por su Ed25519. */
  pqPublicKey: string | null;
  pqPublicKeySignature: string | null;
  /** Migración completa: solo recibe el envoltorio poscuántico. */
  pqComplete: boolean;
  fingerprint: string | null;
}

/** Lo que la bóveda necesita para envolverle la clave del hogar a un miembro. */
async function recipientOf(m: Member): Promise<WrapRecipient> {
  if (!m.publicKey || !m.signingPublicKey) throw new Error('El miembro no tiene claves');
  return {
    userId: m.userId,
    publicKey: await fromBase64(m.publicKey),
    signingPublicKey: await fromBase64(m.signingPublicKey),
    userKeyVersion: m.userKeyVersion ?? 1,
    pqPublicKey: m.pqPublicKey ? await fromBase64(m.pqPublicKey) : null,
    pqPublicKeySignature: m.pqPublicKeySignature ? await fromBase64(m.pqPublicKeySignature) : null,
    pqComplete: m.pqComplete,
  };
}

export interface Invitation {
  id: string;
  /** null si se invitó por @usuario (no se muestra su email) */
  email: string | null;
  username: string | null;
  role: string;
  expiresAt: string;
}

/** Invitación pendiente para mí (la acepto desde la app). */
export interface MyInvitation {
  id: string;
  role: string;
  expiresAt: string;
  invitedBy: { displayName: string; username: string | null };
}

export interface UserSuggestion {
  username: string;
  displayName: string;
}

/** "@ana", "ana" → nombre de usuario; algo con @ en medio → email. */
export function parseInvitee(raw: string): { email: string } | { username: string } | null {
  const v = raw.trim();
  if (/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(v)) return { email: v.toLowerCase() };
  const u = v.replace(/^@/, '').toLowerCase();
  return /^[a-z0-9_.]{3,20}$/.test(u) ? { username: u } : null;
}

/** Miembros, invitaciones y claves del hogar activo. */
@Injectable({ providedIn: 'root' })
export class HouseholdService {
  private readonly http = inject(HttpClient);
  private readonly hh = inject(HouseholdContextService);
  private readonly vault = inject(KeyVaultService);
  private readonly session = inject(SessionService);

  private url(path: string) {
    return `/api/households/${this.hh.requireHousehold().id}/${path}`;
  }

  async members(): Promise<Member[]> {
    const { items } = await firstValueFrom(this.http.get<{ items: Omit<Member, 'fingerprint'>[] }>(this.url('members')));
    return Promise.all(
      items.map(async (m) => ({
        ...m,
        fingerprint: m.publicKey && m.signingPublicKey ? await keyFingerprint(await fromBase64(m.publicKey), await fromBase64(m.signingPublicKey)) : null,
      })),
    );
  }

  async invitations(): Promise<Invitation[]> {
    return (await firstValueFrom(this.http.get<{ items: Invitation[] }>(this.url('invitations')))).items;
  }

  /** Devuelve el link de invitación (el token solo existe en esta respuesta). */
  async invite(who: { email: string } | { username: string }, role: string): Promise<string> {
    const { token } = await firstValueFrom(this.http.post<{ token: string }>(this.url('invitations'), { ...who, role }));
    return `${location.origin}/unirme?token=${encodeURIComponent(token)}`;
  }

  /** Sugerencias al escribir (como al agregar colaboradores en GitHub). */
  async search(q: string): Promise<UserSuggestion[]> {
    const query = q.trim().replace(/^@/, '');
    if (query.length < 2 || query.includes('@')) return [];
    const params = { q: query, householdId: this.hh.requireHousehold().id };
    return (await firstValueFrom(this.http.get<{ items: UserSuggestion[] }>('/api/users/search', { params }))).items;
  }

  async myInvitations(): Promise<MyInvitation[]> {
    return (await firstValueFrom(this.http.get<{ items: MyInvitation[] }>('/api/me/invitations'))).items;
  }

  async acceptMine(id: string) {
    await firstValueFrom(this.http.post(`/api/me/invitations/${id}/accept`, {}));
    await this.reloadSession();
  }

  async declineMine(id: string) {
    await firstValueFrom(this.http.post(`/api/me/invitations/${id}/decline`, {}));
  }

  async revoke(id: string) {
    await firstValueFrom(this.http.delete(this.url(`invitations/${id}`)));
  }

  /** Da acceso: envuelve todas las versiones de la clave del hogar para el miembro. */
  async grant(member: Member) {
    const keys = await this.vault.wrapAllVersionsFor(this.hh.requireHousehold().id, await recipientOf(member));
    await firstValueFrom(this.http.post(this.url(`members/${member.userId}/key`), { keys }));
  }

  async setRole(member: Member, role: string) {
    await firstValueFrom(this.http.put(this.url(`members/${member.userId}`), { role }));
  }

  /** Quita al miembro y rota la clave: lo nuevo ya no lo puede leer. */
  async remove(member: Member) {
    await firstValueFrom(this.http.delete(this.url(`members/${member.userId}`)));
    await this.rotate();
  }

  async rotate() {
    const h = this.hh.requireHousehold();
    const active = (await this.members()).filter((m) => m.status === 'ACTIVE' && m.publicKey);
    const body = await this.vault.rotationFor(h.id, h.currentKeyVersion + 1, await Promise.all(active.map(recipientOf)));
    await firstValueFrom(this.http.post(this.url('keys/rotate'), body));
    const me = await this.session.load();
    await this.vault.reloadHouseholdKeys(me);
    this.vault.resetData();
  }

  async leave() {
    const me = this.session.me()!;
    await firstValueFrom(this.http.delete(this.url(`members/${me.user.id}`)));
    await this.reloadSession();
  }

  async accept(token: string): Promise<{ householdId: string }> {
    const res = await firstValueFrom(this.http.post<{ householdId: string }>('/api/invitations/accept', { token }));
    await this.reloadSession();
    return res;
  }

  /** Cambia el hogar activo: se descartan los datos descifrados del anterior. */
  async switchTo(householdId: string) {
    await firstValueFrom(this.http.put('/api/me/default-household', { householdId }));
    await this.reloadSession();
  }

  /** Nombres de los hogares a los que tengo acceso (descifrados con su clave). */
  async householdNames(): Promise<Map<string, string>> {
    const names = new Map<string, string>();
    for (const h of this.hh.households()) {
      if (h.status !== 'ACTIVE') continue;
      try {
        const p = await decryptPayload<HouseholdPayload>(await fromBase64(h.payload), this.vault.householdKey(h.id, h.keyVersion), payloadAad('households', h.id, h.id, h.keyVersion));
        names.set(h.id, p.name);
      } catch {
        // sin clave todavía
      }
    }
    return names;
  }

  private async reloadSession() {
    const me = await this.session.load();
    await this.vault.reloadHouseholdKeys(me);
    this.vault.resetData();
  }
}
