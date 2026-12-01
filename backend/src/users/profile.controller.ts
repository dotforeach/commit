import { Body, ConflictException, Controller, Get, HttpCode, Put, Query } from '@nestjs/common';
import { CurrentUser, Public } from '@nestjs/authentication';
import { Throttle } from '@nestjs/throttler';
import { z } from 'zod';
import { PrismaService } from '../prisma/prisma.service.js';
import { isUniqueUsernameViolation, usernameSchema } from './username.js';

const setUsername = z.object({ username: usernameSchema });
const setDiscoverable = z.object({ discoverable: z.boolean() });
const availability = z.object({ username: z.string().max(40) });
const search = z.object({ q: z.string().trim().max(40), householdId: z.uuid().optional() });

/** Cuántas sugerencias devuelve la búsqueda (como mucho). */
export const SEARCH_LIMIT = 8;

/**
 * Nombre de usuario y búsqueda de personas (para invitar a un hogar). La búsqueda solo muestra
 * a quien eligió aparecer, nunca el email, con un mínimo de 2 caracteres y un tope de resultados.
 */
@Controller()
export class ProfileController {
  constructor(private readonly prisma: PrismaService) {}

  // Público: se usa en el registro, antes de tener sesión
  @Public()
  @Get('users/username-available')
  @Throttle({ default: { ttl: 60_000, limit: 60 } })
  async available(@Query({ schema: availability }) query: z.infer<typeof availability>) {
    const parsed = usernameSchema.safeParse(query.username);
    if (!parsed.success) return { available: false, reason: parsed.error.issues[0]?.message };
    const taken = await this.prisma.user.findUnique({ where: { username: parsed.data }, select: { id: true } });
    return { available: !taken, username: parsed.data };
  }

  @Put('me/username')
  @Throttle({ default: { ttl: 60_000, limit: 10 } })
  async setUsername(@CurrentUser('id') userId: string, @Body({ schema: setUsername }) body: z.infer<typeof setUsername>) {
    try {
      await this.prisma.user.update({ where: { id: userId }, data: { username: body.username } });
    } catch (e) {
      if (isUniqueUsernameViolation(e)) throw new ConflictException('Ese nombre de usuario ya está en uso');
      throw e;
    }
    return { username: body.username };
  }

  @Put('me/discoverable')
  @HttpCode(204)
  async setDiscoverable(@CurrentUser('id') userId: string, @Body({ schema: setDiscoverable }) body: z.infer<typeof setDiscoverable>) {
    await this.prisma.user.update({ where: { id: userId }, data: { discoverable: body.discoverable } });
  }

  /** Sugerencias al invitar: por comienzo del @usuario o del nombre. Excluye a quien ya es miembro. */
  @Get('users/search')
  @Throttle({ default: { ttl: 60_000, limit: 30 } })
  async search(@CurrentUser('id') userId: string, @Query({ schema: search }) query: z.infer<typeof search>) {
    const q = query.q.replace(/^@/, '');
    if (q.length < 2) return { items: [] };
    let exclude: string[] = [];
    if (query.householdId) {
      const me = await this.prisma.householdMember.findUnique({ where: { householdId_userId: { householdId: query.householdId, userId } } });
      if (me?.status === 'ACTIVE') exclude = (await this.prisma.householdMember.findMany({ where: { householdId: query.householdId }, select: { userId: true } })).map((m) => m.userId);
    }
    const rows = await this.prisma.user.findMany({
      where: {
        id: { notIn: [userId, ...exclude] },
        discoverable: true,
        deletedAt: null,
        username: { not: null },
        OR: [{ username: { startsWith: q, mode: 'insensitive' } }, { displayName: { startsWith: q, mode: 'insensitive' } }],
      },
      select: { username: true, displayName: true },
      orderBy: { username: 'asc' },
      take: SEARCH_LIMIT,
    });
    return { items: rows };
  }
}
