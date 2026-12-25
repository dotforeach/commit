// Historial del asistente: se cifra en el navegador y se sincroniza con la app. El servidor guarda
// los bytes y solo se los da a su dueño. Mismo formato que mobile/lib/data/ai/history.dart.
import { HttpClient } from '@angular/common/http';
import { Injectable, inject } from '@angular/core';
import { firstValueFrom } from 'rxjs';
import { HouseholdContextService } from '../../core/households/household-context.service';
import type { DraftKind } from './drafts';

/** Propuesta tal como quedó en la conversación (solo para mostrarla). */
export interface SavedDraft {
  kind: DraftKind;
  amount: string;
  currency: string;
  description: string;
  status: 'pending' | 'saved' | 'discarded';
}

export interface MessagePayload {
  role: 'user' | 'assistant';
  text: string;
  error?: boolean;
  /** Se envió con una foto (la foto no se guarda en el historial). */
  photo?: boolean;
  drafts?: SavedDraft[];
  usage?: { input: number; output: number };
}
export type SavedMessage = MessagePayload & { id: string };

export interface ConversationInfo {
  id: string;
  title: string;
  updatedAt: string;
}

interface Row {
  id: string;
  payload: string;
  keyVersion: number;
}

/** Un registro que no se puede descifrar se omite, para no perder el resto del historial. */
async function readable<T>(rows: Promise<T>[]): Promise<T[]> {
  return (await Promise.allSettled(rows)).flatMap((r) => (r.status === 'fulfilled' ? [r.value] : []));
}

export const conversationTitle = (question: string) => (question.length > 80 ? `${question.slice(0, 80)}…` : question);

@Injectable({ providedIn: 'root' })
export class AiHistoryService {
  private readonly http = inject(HttpClient);
  private readonly household = inject(HouseholdContextService);

  /** La URL se fija con el hogar del momento: un cambio de hogar no redirige una escritura. */
  base() {
    return `/api/households/${this.household.requireHousehold().id}/ai/conversations`;
  }

  async list(): Promise<ConversationInfo[]> {
    const { items } = await firstValueFrom(this.http.get<{ items: (Row & { updatedAt: string })[] }>(this.base()));
    return readable(items.map(async (r) => ({ id: r.id, updatedAt: r.updatedAt, title: (await this.household.open<{ title: string }>('ai_conversations', r.id, r.payload, r.keyVersion)).title })));
  }

  async messages(conversationId: string): Promise<SavedMessage[]> {
    const res = await firstValueFrom(this.http.get<{ messages: Row[] }>(`${this.base()}/${conversationId}`));
    return readable(res.messages.map(async (r) => ({ ...(await this.household.open<MessagePayload>('ai_messages', r.id, r.payload, r.keyVersion)), id: r.id })));
  }

  async create(base: string, id: string, title: string) {
    await firstValueFrom(this.http.post(base, { id, ...(await this.household.seal('ai_conversations', id, { title })) }));
  }

  async append(base: string, conversationId: string, messages: SavedMessage[]) {
    const items = await Promise.all(messages.map(async ({ id, ...payload }) => ({ id, ...(await this.household.seal('ai_messages', id, payload)) })));
    await firstValueFrom(this.http.post(`${base}/${conversationId}/messages`, { items }));
  }

  async update(base: string, conversationId: string, { id, ...payload }: SavedMessage) {
    await firstValueFrom(this.http.put(`${base}/${conversationId}/messages/${id}`, await this.household.seal('ai_messages', id, payload)));
  }

  async remove(conversationId: string) {
    await firstValueFrom(this.http.delete(`${this.base()}/${conversationId}`));
  }

  async clear() {
    await firstValueFrom(this.http.delete(this.base()));
  }
}
