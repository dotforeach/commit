import { BadRequestException, ConflictException, Inject, Injectable, Logger, NotFoundException, OnModuleDestroy } from '@nestjs/common';
import type { Redis } from 'ioredis';
import { Observable } from 'rxjs';
import { z } from 'zod';
import { Prisma } from '../generated/prisma/client.js';
import { HouseholdAccessService } from '../households/household-access.service.js';
import { PushService } from '../notifications/push.service.js';
import { PrismaService } from '../prisma/prisma.service.js';
import { REDIS } from '../redis/redis.constants.js';

/** Tamaño máximo del contenido cifrado (≈ 4000 caracteres de texto). */
const MAX_PAYLOAD = 16 * 1024;
const HEARTBEAT_MS = 25_000;
const ONLINE_TTL_S = 60;

export const sendSchema = z
  .object({
    id: z.uuid(),
    kind: z.enum(['HOUSEHOLD', 'DIRECT']),
    recipientId: z.uuid().optional(),
    payload: z.base64().max(Math.ceil((MAX_PAYLOAD * 4) / 3) + 4),
    keyVersion: z.number().int().positive().optional(),
  })
  .refine((m) => (m.kind === 'DIRECT' ? !!m.recipientId && m.keyVersion === undefined : !m.recipientId && m.keyVersion !== undefined), 'Mensaje mal formado');
export type SendInput = z.infer<typeof sendSchema>;

/** "household" (chat del hogar) o el ID de la otra persona (privado). */
export const conversationSchema = z.union([z.literal('household'), z.uuid()]);
export const listSchema = z.object({ before: z.iso.datetime().optional(), limit: z.coerce.number().int().min(1).max(100).default(50) });

export interface MessageDto {
  id: string;
  kind: 'HOUSEHOLD' | 'DIRECT';
  senderId: string;
  recipientId: string | null;
  payload: string;
  keyVersion: number | null;
  createdAt: string;
}

const toDto = (m: { id: string; kind: 'HOUSEHOLD' | 'DIRECT'; senderId: string; recipientId: string | null; payload: Uint8Array; keyVersion: number | null; createdAt: Date }): MessageDto => ({
  id: m.id,
  kind: m.kind,
  senderId: m.senderId,
  recipientId: m.recipientId,
  payload: Buffer.from(m.payload).toString('base64'),
  keyVersion: m.keyVersion,
  createdAt: m.createdAt.toISOString(),
});

const channel = (householdId: string) => `messages:${householdId}`;
const onlineKey = (userId: string) => `online:${userId}`;

/**
 * Mensajes entre miembros de un hogar. El contenido llega CIFRADO desde el navegador (chat del
 * hogar: clave del hogar; privado: crypto_box entre las dos personas) y el servidor solo lo guarda
 * y lo reparte: nunca lo abre ni lo registra. Solo los miembros activos leen o escriben.
 */
@Injectable()
export class MessagesService implements OnModuleDestroy {
  private readonly logger = new Logger(MessagesService.name);
  private subscriber: Redis | null = null;
  private readonly listeners = new Map<string, Set<(m: MessageDto) => void>>();

  constructor(
    private readonly prisma: PrismaService,
    private readonly access: HouseholdAccessService,
    private readonly push: PushService,
    @Inject(REDIS) private readonly redis: Redis,
  ) {}

  async onModuleDestroy() {
    await this.subscriber?.quit();
  }

  async send(householdId: string, userId: string, input: SendInput): Promise<MessageDto> {
    const { currentKeyVersion } = await this.access.require(householdId, userId, 'read');
    if (input.kind === 'HOUSEHOLD' && input.keyVersion !== currentKeyVersion) throw new ConflictException('La clave del hogar cambió: recarga la app');
    if (input.kind === 'DIRECT') {
      if (input.recipientId === userId) throw new BadRequestException('No puedes escribirte a ti');
      const r = await this.prisma.householdMember.findUnique({ where: { householdId_userId: { householdId, userId: input.recipientId! } } });
      if (!r || r.status !== 'ACTIVE') throw new NotFoundException('Esa persona no es miembro del hogar');
    }
    const payload = Buffer.from(input.payload, 'base64');
    if (payload.length === 0 || payload.length > MAX_PAYLOAD) throw new BadRequestException('Mensaje demasiado largo');
    let row;
    try {
      row = await this.prisma.message.create({
        data: { id: input.id, householdId, kind: input.kind, senderId: userId, recipientId: input.recipientId ?? null, payload, keyVersion: input.keyVersion ?? null },
      });
    } catch (e) {
      if (e instanceof Prisma.PrismaClientKnownRequestError && e.code === 'P2002') {
        // Reintento del mismo mensaje (mismo ID): idempotente si es de esta persona
        const prev = await this.prisma.message.findFirst({ where: { id: input.id, householdId, senderId: userId } });
        if (prev) return toDto(prev);
        throw new ConflictException('ID de mensaje en uso');
      }
      throw e;
    }
    const dto = toDto(row);
    await this.redis.publish(channel(householdId), JSON.stringify(dto));
    void this.notifyOffline(householdId, userId, dto);
    return dto;
  }

  async list(householdId: string, userId: string, conversation: string, q: z.infer<typeof listSchema>): Promise<{ items: MessageDto[] }> {
    await this.access.require(householdId, userId, 'read');
    const rows = await this.prisma.message.findMany({
      where: { householdId, ...this.conversationWhere(userId, conversation), ...(q.before ? { createdAt: { lt: new Date(q.before) } } : {}) },
      orderBy: { createdAt: 'desc' },
      take: q.limit,
    });
    return { items: rows.reverse().map(toDto) };
  }

  /** No leídos por conversación (solo mensajes de otras personas). */
  async conversations(householdId: string, userId: string) {
    await this.access.require(householdId, userId, 'read');
    const reads = await this.prisma.conversationRead.findMany({ where: { userId, householdId } });
    const lastRead = new Map(reads.map((r) => [r.conversation, r.lastReadAt]));
    const since = (c: string) => lastRead.get(c) ?? new Date(0);
    const household = await this.prisma.message.count({ where: { householdId, kind: 'HOUSEHOLD', senderId: { not: userId }, createdAt: { gt: since('household') } } });
    const senders = await this.prisma.message.groupBy({ by: ['senderId'], where: { householdId, kind: 'DIRECT', recipientId: userId } });
    const direct: Record<string, number> = {};
    for (const { senderId } of senders) {
      const n = await this.prisma.message.count({ where: { householdId, kind: 'DIRECT', senderId, recipientId: userId, createdAt: { gt: since(senderId) } } });
      if (n > 0) direct[senderId] = n;
    }
    return { household, direct, total: household + Object.values(direct).reduce((a, b) => a + b, 0) };
  }

  async markRead(householdId: string, userId: string, conversation: string) {
    await this.access.require(householdId, userId, 'read');
    const lastReadAt = new Date();
    await this.prisma.conversationRead.upsert({
      where: { userId_householdId_conversation: { userId, householdId, conversation } },
      create: { userId, householdId, conversation, lastReadAt },
      update: { lastReadAt },
    });
  }

  /**
   * Mensajes nuevos en tiempo real (SSE). Solo llega lo que la persona puede leer. Cada latido
   * vuelve a comprobar que siga siendo miembro activo: si la quitaron del hogar, se corta.
   */
  async stream(householdId: string, userId: string): Promise<Observable<{ data: MessageDto | { type: 'ping' } }>> {
    await this.access.require(householdId, userId, 'read');
    await this.ensureSubscriber();
    return new Observable((sub) => {
      const listener = (m: MessageDto) => {
        if (m.kind === 'HOUSEHOLD' || m.senderId === userId || m.recipientId === userId) sub.next({ data: m });
      };
      const set = this.listeners.get(householdId) ?? new Set();
      set.add(listener);
      this.listeners.set(householdId, set);
      void this.redis.set(onlineKey(userId), '1', 'EX', ONLINE_TTL_S);
      const beat = setInterval(() => {
        void this.access.require(householdId, userId, 'read').then(
          () => {
            void this.redis.set(onlineKey(userId), '1', 'EX', ONLINE_TTL_S);
            sub.next({ data: { type: 'ping' } });
          },
          () => sub.complete(),
        );
      }, HEARTBEAT_MS);
      return () => {
        clearInterval(beat);
        set.delete(listener);
        if (set.size === 0) this.listeners.delete(householdId);
        void this.redis.del(onlineKey(userId));
      };
    });
  }

  private conversationWhere(userId: string, conversation: string): Prisma.MessageWhereInput {
    if (conversation === 'household') return { kind: 'HOUSEHOLD' };
    return {
      kind: 'DIRECT',
      OR: [
        { senderId: userId, recipientId: conversation },
        { senderId: conversation, recipientId: userId },
      ],
    };
  }

  private async ensureSubscriber() {
    if (this.subscriber) return;
    this.subscriber = this.redis.duplicate();
    await this.subscriber.psubscribe('messages:*');
    this.subscriber.on('pmessage', (_pattern, ch, raw) => {
      const set = this.listeners.get(ch.slice('messages:'.length));
      if (!set) return;
      const m = JSON.parse(raw) as MessageDto;
      for (const l of set) l(m);
    });
  }

  /** Aviso push genérico (sin contenido) a quien no tiene la app abierta. */
  private async notifyOffline(householdId: string, senderId: string, m: MessageDto) {
    try {
      const recipients =
        m.kind === 'DIRECT'
          ? [m.recipientId!]
          : (await this.prisma.householdMember.findMany({ where: { householdId, status: 'ACTIVE', userId: { not: senderId } }, select: { userId: true } })).map((x) => x.userId);
      const sender = await this.prisma.user.findUnique({ where: { id: senderId }, select: { displayName: true } });
      for (const uid of recipients) {
        if (await this.redis.exists(onlineKey(uid))) continue;
        await this.push.notify(uid, m.kind === 'DIRECT' ? `${sender?.displayName ?? 'Alguien'} te escribió` : `Nuevo mensaje en el chat del hogar`);
      }
    } catch {
      this.logger.warn('No se pudo enviar el aviso de mensaje nuevo');
    }
  }
}
