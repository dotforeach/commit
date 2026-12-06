import { HttpClient, HttpErrorResponse } from '@angular/common/http';
import { Injectable, computed, effect, inject, signal, untracked } from '@angular/core';
import { firstValueFrom, Subject } from 'rxjs';
import { v7 as uuidv7 } from 'uuid';
import { AuthService } from '../../core/auth/auth.service';
import { aeadDecrypt, aeadEncrypt } from '../../core/crypto/aead';
import { KeyVaultService, recipientFromMember } from '../../core/crypto/key-vault.service';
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

/** Mi copia de la clave de una conversación privada (GET …/messages/direct-keys/:peerId). */
interface DirectKeyDto {
  wrappedKeyPq: string;
  signaturePq: string;
  createdById: string;
}

/** AAD de un mensaje privado cifrado con la clave de la conversación. */
const directAad = (id: string, householdId: string) => `messages:direct:${id}:${householdId}`;

/**
 * Mensajes del hogar. Todo se cifra y descifra aquí, en el navegador:
 * - chat del hogar: con la clave del hogar (como el resto de sus datos);
 * - privados: con la clave de la conversación, envuelta con X-Wing (poscuántico) para cada una de
 *   las dos personas; si alguna todavía no migró, con crypto_box entre las dos claves X25519.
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
  /** hogar:persona → clave de la conversación (solo en memoria; se borra al bloquear o cambiar de hogar). */
  private directKeys = new Map<string, Promise<Uint8Array | null>>();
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
      const sealed = JSON.stringify(envelope(id, me, conversation, text));
      const key = await this.conversationKey(conversation, true);
      if (key) {
        const blob = await aeadEncrypt(sealed, key, directAad(id, this.hh.requireHousehold().id));
        body = { id, kind: 'DIRECT', recipientId: conversation, payload: await toBase64(blob), keyVersion: 1 };
      } else {
        const peer = await fromBase64((await this.member(conversation)).publicKey!);
        const blob = await this.vault.boxFor(peer, new TextEncoder().encode(sealed));
        body = { id, kind: 'DIRECT', recipientId: conversation, payload: await toBase64(blob) };
      }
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
      let plain: Uint8Array;
      if (m.keyVersion === 1) {
        const key = await this.conversationKey(conversation, false);
        if (!key) throw new Error('Sin clave de conversación');
        plain = await aeadDecrypt(await fromBase64(m.payload), key, directAad(m.id, this.hh.requireHousehold().id));
      } else {
        plain = await this.vault.boxOpen(await fromBase64((await this.member(conversation)).publicKey!), await fromBase64(m.payload));
      }
      return { ...base, text: checkEnvelope(JSON.parse(new TextDecoder().decode(plain)), m) };
    } catch {
      return { ...base, text: null };
    }
  }

  private async member(userId: string): Promise<Member> {
    let member = this.members().find((x) => x.userId === userId);
    if (!member) member = (await this.loadMembers()).find((x) => x.userId === userId);
    if (!member?.publicKey || member.status !== 'ACTIVE') throw new Error('Esa persona no es miembro activo');
    return member;
  }

  /**
   * Clave de la conversación con esa persona (X-Wing). Con `create`, si todavía no existe y las dos
   * tenemos clave poscuántica, la creo. null: hay que usar el formato clásico.
   */
  private conversationKey(peerId: string, create: boolean): Promise<Uint8Array | null> {
    const cacheKey = `${this.hh.requireHousehold().id}:${peerId}`;
    let p = this.directKeys.get(cacheKey);
    if (!p) {
      p = this.loadDirectKey(peerId, create);
      this.directKeys.set(cacheKey, p);
      // Lo que no se pudo (todavía) no queda guardado: se reintenta la próxima vez
      p.then(
        (k) => k || this.directKeys.delete(cacheKey),
        () => this.directKeys.delete(cacheKey),
      );
    }
    return p;
  }

  private async loadDirectKey(peerId: string, create: boolean): Promise<Uint8Array | null> {
    const me = this.session.me();
    const hid = this.hh.requireHousehold().id;
    if (!me || !(await this.vault.canUseDirectKeys(me))) return null;
    const recipient = await recipientFromMember(await this.member(peerId));
    const url = this.url(`/direct-keys/${peerId}`);
    const fetchMine = async () => {
      try {
        return await firstValueFrom(this.http.get<DirectKeyDto>(url));
      } catch (e) {
        if (e instanceof HttpErrorResponse && e.status === 404) return null;
        throw e;
      }
    };
    let dto = await fetchMine();
    if (!dto) {
      if (!create || !recipient.pqPublicKey) return null;
      const { key, body } = await this.vault.newDirectKey(hid, me.user.id, recipient);
      try {
        await firstValueFrom(this.http.post(url, body));
        return key;
      } catch (e) {
        // Las dos escribimos a la vez: vale la que quedó guardada
        if (!(e instanceof HttpErrorResponse && e.status === 409)) throw e;
        dto = await fetchMine();
        if (!dto) return null;
      }
    }
    return this.vault.openDirectKey(hid, me.user.id, recipient, dto);
  }

  private stop() {
    this.directKeys = new Map();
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
