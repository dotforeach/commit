import { Body, Controller, Get, Header, HttpCode, Module, NotFoundException, Post, Req, Res } from '@nestjs/common';
import { z } from 'zod';
import type { Request, Response } from 'express';
import { ConfigService } from '@nestjs/config';
import { Public } from '@nestjs/authentication';
import { Throttle } from '@nestjs/throttler';
import type { Env } from '../config/env.schema.js';
import { AuthModule } from '../auth/auth.module.js';
import { PrismaService } from '../prisma/prisma.service.js';
import { AdminAccess } from './admin-access.service.js';
import { isAdminToken } from './admin-auth.js';
import { ADMIN_PANEL_HTML } from './admin-panel.js';

const DAY = 86_400_000;
const LOGIN_LIMIT = { default: { ttl: 60_000, limit: 10 } };
const loginSchema = z.object({ email: z.email().max(254), password: z.string().min(1).max(256), code: z.string().regex(/^\d{6}$/).optional() });
const grantSchema = z.object({ email: z.email().max(254), operator: z.boolean().default(true), resetTotp: z.boolean().default(false) });

/** "ana.perez@gmail.com" → "an***@gmail.com": para reconocer cuentas sin exponer el correo. */
export function maskEmail(email: string): string {
  const [local = '', domain = ''] = email.split('@');
  return `${local.slice(0, 2)}***@${domain}`;
}

/**
 * Panel de operador: cuánta gente usa el producto. Solo cifras y metadatos que el servidor ya conoce
 * en claro (altas, verificación, último inicio de sesión, conteos de filas). Nunca toca `payload`:
 * ni montos, ni nombres, ni notas, ni categorías. Los correos salen enmascarados.
 */
@Public()
@Controller('admin')
export class AdminController {
  constructor(
    private readonly prisma: PrismaService,
    private readonly config: ConfigService<Env, true>,
    private readonly access: AdminAccess,
  ) {}

  /** La página no lleva datos: pide el token y llama a /admin/stats desde el navegador. */
  @Get('panel')
  @Header('Content-Type', 'text/html; charset=utf-8')
  @Header('Content-Security-Policy', "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; base-uri 'none'; form-action 'none'")
  @Header('Cache-Control', 'no-store')
  panel() {
    return ADMIN_PANEL_HTML;
  }

  /** Correo + contraseña (+ código TOTP). Sin código dice qué falta; con código abre la sesión. */
  @Post('login')
  @HttpCode(200)
  @Header('Cache-Control', 'no-store')
  @Throttle(LOGIN_LIMIT)
  login(@Body({ schema: loginSchema }) body: z.infer<typeof loginSchema>, @Res({ passthrough: true }) res: Response) {
    return this.access.login(body.email, body.password, body.code, res);
  }

  @Post('logout')
  @HttpCode(204)
  logout(@Res({ passthrough: true }) res: Response) {
    this.access.logout(res);
  }

  @Get('session')
  @Header('Cache-Control', 'no-store')
  @Throttle({ default: { ttl: 60_000, limit: 60 } })
  async session(@Req() req: Request) {
    const user = await this.access.sessionUser(req);
    if (!user) throw new NotFoundException();
    return { email: user.email };
  }

  /** Conceder o quitar el rol de operador, o reiniciar su 2FA. Solo con ADMIN_TOKEN (una sesión no basta). */
  @Post('operators')
  @HttpCode(200)
  @Header('Cache-Control', 'no-store')
  @Throttle({ default: { ttl: 60_000, limit: 10 } })
  async operators(@Req() req: Request, @Body({ schema: grantSchema }) body: z.infer<typeof grantSchema>) {
    if (!isAdminToken(this.config, req.headers['x-admin-token'] as string | undefined)) throw new NotFoundException();
    return this.access.grant(body.email, body.operator, body.resetTotp);
  }

  @Get('stats')
  @Header('Cache-Control', 'no-store')
  @Throttle({ default: { ttl: 60_000, limit: 20 } })
  async stats(@Req() req: Request) {
    if (!(await this.access.authorize(req))) throw new NotFoundException();
    const p = this.prisma;
    const since = (days: number) => new Date(Date.now() - days * DAY);
    const live = { deletedAt: null };
    const activeSince = async (days: number) => {
      const r = await p.$queryRaw<{ n: number }[]>`SELECT COUNT(DISTINCT d."userId")::int AS n FROM known_devices d JOIN users u ON u.id = d."userId" WHERE u."deletedAt" IS NULL AND d."lastSeenAt" >= ${since(days)}`;
      return r[0]?.n ?? 0;
    };
    const [total, verified, onboarded, deleted, new7, new30, active1, active7, active30, households, sharedHouseholds, transactions, transactions30, subs, receipts30, whatsapp, push, learnDone, learnUsers, signupsByDay, users] = await Promise.all([
      p.user.count({ where: live }),
      p.user.count({ where: { ...live, emailVerifiedAt: { not: null } } }),
      p.user.count({ where: { ...live, onboardingCompletedAt: { not: null } } }),
      p.user.count({ where: { deletedAt: { not: null } } }),
      p.user.count({ where: { ...live, createdAt: { gte: since(7) } } }),
      p.user.count({ where: { ...live, createdAt: { gte: since(30) } } }),
      activeSince(1),
      activeSince(7),
      activeSince(30),
      p.household.count(),
      p.household.count({ where: { isPersonal: false } }),
      p.transaction.count({ where: { deletedAt: null } }),
      p.transaction.count({ where: { deletedAt: null, createdAt: { gte: since(30) } } }),
      p.subscription.groupBy({ by: ['plan', 'status'], _count: { _all: true } }),
      p.receiptEvent.count({ where: { createdAt: { gte: since(30) } } }),
      p.whatsappLink.count(),
      p.pushSubscription.count(),
      p.learningCompletion.count(),
      p.learningCompletion.groupBy({ by: ['userId'] }).then((r) => r.length),
      p.$queryRaw<{ day: string; n: number }[]>`SELECT to_char(("createdAt" AT TIME ZONE 'America/Panama')::date, 'YYYY-MM-DD') AS day, COUNT(*)::int AS n FROM users WHERE "deletedAt" IS NULL AND "createdAt" >= ${since(30)} GROUP BY 1 ORDER BY 1`,
      p.user.findMany({
        where: live,
        orderBy: { createdAt: 'desc' },
        take: 1000,
        select: {
          id: true,
          email: true,
          username: true,
          createdAt: true,
          emailVerifiedAt: true,
          onboardingCompletedAt: true,
          subscription: { select: { plan: true, status: true } },
          knownDevices: { select: { lastSeenAt: true }, orderBy: { lastSeenAt: 'desc' }, take: 1 },
          _count: { select: { memberships: true, transactionsCreated: true, learningCompletions: true } },
        },
      }),
    ]);
    return {
      generatedAt: new Date(),
      users: { total, verified, onboarded, deleted, new7, new30, active1, active7, active30 },
      households: { total: households, shared: sharedHouseholds },
      transactions: { total: transactions, last30: transactions30 },
      subscriptions: subs.map((s) => ({ plan: s.plan, status: s.status, count: s._count._all })),
      receiptsLast30: receipts30,
      whatsappLinks: whatsapp,
      pushDevices: push,
      learning: { completions: learnDone, users: learnUsers },
      signupsByDay,
      list: users.map((u) => ({
        id: u.id.slice(0, 8),
        who: u.username ? `@${u.username}` : maskEmail(u.email),
        email: maskEmail(u.email),
        createdAt: u.createdAt,
        verified: u.emailVerifiedAt !== null,
        onboarded: u.onboardingCompletedAt !== null,
        lastLoginAt: u.knownDevices[0]?.lastSeenAt ?? null,
        households: u._count.memberships,
        transactions: u._count.transactionsCreated,
        lessons: u._count.learningCompletions,
        plan: u.subscription ? `${u.subscription.plan}/${u.subscription.status}` : null,
      })),
    };
  }
}

@Module({ imports: [AuthModule], controllers: [AdminController], providers: [AdminAccess], exports: [AdminAccess] })
export class AdminModule {}
