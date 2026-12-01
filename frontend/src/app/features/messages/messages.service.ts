import { HttpClient } from '@angular/common/http';
import { Injectable, computed, effect, inject, signal, untracked } from '@angular/core';
import { firstValueFrom, Subject } from 'rxjs';
import { v7 as uuidv7 } from 'uuid';
import { AuthService } from '../../core/auth/auth.service';
import { KeyVaultService } from '../../core/crypto/key-vault.service';
import { fromBase64, toBase64 } from '../../core/crypto/sodium';
import { HouseholdContextService } from '../../core/households/household-context.service';
import { SessionService } from '../../core/session/session.service';
import { HouseholdService, type Member } from '../household/household.service';
import { checkEnvelope, cleanText, envelope, parseSse, type MessageBody } from './message-codec';

/** Como llega del servidor (contenido cifrado). */
export interface MessageDto {
  id: string;
  kind: 'HOUSEHOLD' | 'DIRECT';
  senderId: string;
  recipientId: string | null;
  payload: string;
  keyVersion: number | null;
  createdAt: string;
}

/** Ya descifrado, listo para mostrar. `text` null: no se pudo abrir. */
export interface ChatMessage {
  id: string;
  conversation: string;
  senderId: string;
  mine: boolean;
  text: string | null;
  createdAt: string;
}

export interface Unread {
  household: number;
  direct: Record<string, number>;
  total: number;
}

const EMPTY: Unread = { household: 0, direct: {}, total: 0 };

/**
 * Mensajes del hogar. Todo se cifra y descifra aquí, en el navegador:
 * - chat del hogar: con la clave del hogar (como el resto de sus datos);
 * - privados: con crypto_box entre mi clave y la de la otra persona (nadie más los abre).
 * Los nuevos llegan en tiempo real por SSE mientras la app está abierta.
 */
@Injectable({ providedIn: 'root' })
export class MessagesService {
  private readonly http = inject(HttpClient);
  private readonly auth = inject(AuthService);
  private readonly vault = inject(KeyVaultService);
  private readonly hh = inject(HouseholdContextService);
  private readonly session = inject(SessionService);
  private readonly household = inject(HouseholdService);

  readonly unread = signal<Unread>(EMPTY);
  readonly members = signal<Member[]>([]);
  readonly live = signal(false);
  /** Conversación abierta en pantalla (sus mensajes no cuentan como no leídos). */
  readonly open = signal<string | null>(null);
  readonly incoming = new Subject<ChatMessage>();

  private readonly myId = computed(() => this.session.me()?.user.id ?? null);
  private abort: AbortController | null = null;
  private started = false;

  constructor() {
    // Al desbloquear o cambiar de hogar se reinicia; al bloquear se corta.
    effect(() => {
      const unlocked = this.vault.isUnlocked();
      const hid = this.hh.householdId();
      this.vault.generation();
      untracked(() => {
        this.stop();
        if (unlocked && hid && this.started) void this.connect(hid);
      });
    });
  }

  /** Arranca el canal en vivo (se llama desde la barra superior, una vez desbloqueado). */
  start() {
    if (this.started) return;
    this.started = true;
    const hid = this.hh.householdId();
    if (this.vault.isUnlocked() && hid) void this.connect(hid);
  }

  private url(path: string) {
    return `/api/households/${this.hh.requireHousehold().id}/messages${path}`;
  }

  async loadMembers(): Promise<Member[]> {
    const m = await this.household.members();
    this.members.set(m);
    return m;
  }

  async refreshUnread() {
    try {
      this.unread.set(await firstValueFrom(this.http.get<Unread>(this.url('/conversations'))));
    } catch {
      // sin conexión: se mantiene lo último
    }
  }

  async history(conversation: string, before?: string): Promise<ChatMessage[]> {
    const params: Record<string, string> = { limit: '50', ...(before ? { before } : {}) };
    const { items } = await firstValueFrom(this.http.get<{ items: MessageDto[] }>(this.url(`/conversations/${conversation}`), { params }));
    return Promise.all(items.map((m) => this.decrypt(m)));
  }

  async markRead(conversation: string) {
    await firstValueFrom(this.http.put(this.url(`/conversations/${conversation}/read`), {}));
    this.unread.update((u) => {
      const direct = { ...u.direct };
      let household = u.household;
      if (conversation === 'household') household = 0;
      else delete direct[conversation];
      return { household, direct, total: household + Object.values(direct).reduce((a, b) => a + b, 0) };
    });
  }

  async send(conversation: string, raw: string): Promise<ChatMessage> {
    const text = cleanText(raw);
    if (!text) throw new Error('vacío');
    const id = uuidv7();
    const me = this.myId()!;
    let body: Record<string, unknown>;
    if (conversation === 'household') {
      const { payload, keyVersion } = await this.hh.seal<MessageBody>('messages', id, { text });
      body = { id, kind: 'HOUSEHOLD', payload, keyVersion };
    } else {
      const peer = await this.peerKey(conversation);
      const blob = await this.vault.boxFor(peer, new TextEncoder().encode(JSON.stringify(envelope(id, me, conversation, text))));
      body = { id, kind: 'DIRECT', recipientId: conversation, payload: await toBase64(blob) };
    }
    const dto = await firstValueFrom(this.http.post<MessageDto>(this.url(''), body));
    return { id: dto.id, conversation, senderId: me, mine: true, text, createdAt: dto.createdAt };
  }

  /** Conversación a la que pertenece un mensaje, desde mi punto de vista. */
  conversationOf(m: Pick<MessageDto, 'kind' | 'senderId' | 'recipientId'>): string {
    if (m.kind === 'HOUSEHOLD') return 'household';
    return m.senderId === this.myId() ? m.recipientId! : m.senderId;
  }

  async decrypt(m: MessageDto): Promise<ChatMessage> {
    const conversation = this.conversationOf(m);
    const base = { id: m.id, conversation, senderId: m.senderId, mine: m.senderId === this.myId(), createdAt: m.createdAt };
    try {
      if (m.kind === 'HOUSEHOLD') {
        const body = await this.hh.open<MessageBody>('messages', m.id, m.payload, m.keyVersion!);
        return { ...base, text: typeof body.text === 'string' ? body.text : null };
      }
      const plain = await this.vault.boxOpen(await this.peerKey(conversation), await fromBase64(m.payload));
      return { ...base, text: checkEnvelope(JSON.parse(new TextDecoder().decode(plain)), m) };
    } catch {
      return { ...base, text: null };
    }
  }

  private async peerKey(userId: string): Promise<Uint8Array> {
    let member = this.members().find((x) => x.userId === userId);
    if (!member) member = (await this.loadMembers()).find((x) => x.userId === userId);
    if (!member?.publicKey || member.status !== 'ACTIVE') throw new Error('Esa persona no es miembro activo');
    return fromBase64(member.publicKey);
  }

  private stop() {
    this.abort?.abort();
    this.abort = null;
    this.live.set(false);
    this.unread.set(EMPTY);
  }

  /** Lee el SSE con fetch (para mandar el token); se reconecta con espera creciente. */
  private async connect(householdId: string) {
    const ctrl = new AbortController();
    this.abort = ctrl;
    let delay = 2000;
    while (!ctrl.signal.aborted) {
      try {
        await this.refreshUnread();
        const res = await fetch(`/api/households/${householdId}/messages/stream`, {
          headers: { Authorization: `Bearer ${this.auth.accessToken() ?? ''}`, Accept: 'text/event-stream' },
          signal: ctrl.signal,
        });
        if (res.status === 401) {
          if (!(await this.auth.refresh())) return;
          continue;
        }
        if (!res.ok || !res.body) throw new Error(`SSE ${res.status}`);
        this.live.set(true);
        delay = 2000;
        const reader = res.body.pipeThrough(new TextDecoderStream()).getReader();
        let buffer = '';
        for (;;) {
          const { value, done } = await reader.read();
          if (done) break;
          const parsed = parseSse(buffer + value);
          buffer = parsed.rest;
          for (const data of parsed.events) await this.onEvent(data);
        }
      } catch {
        if (ctrl.signal.aborted) return;
      }
      this.live.set(false);
      await new Promise((r) => setTimeout(r, delay));
      delay = Math.min(delay * 2, 30_000);
    }
  }

  private async onEvent(data: string) {
    const m = JSON.parse(data) as MessageDto | { type: 'ping' };
    if ('type' in m) return;
    const msg = await this.decrypt(m);
    this.incoming.next(msg);
    if (msg.mine || this.open() === msg.conversation) return;
    this.unread.update((u) => {
      const direct = { ...u.direct };
      const household = msg.conversation === 'household' ? u.household + 1 : u.household;
      if (msg.conversation !== 'household') direct[msg.conversation] = (direct[msg.conversation] ?? 0) + 1;
      return { household, direct, total: u.total + 1 };
    });
  }
}
