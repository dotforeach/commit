import { Body, Controller, Get, Header, HttpCode, Module, NotFoundException, Put, Req } from '@nestjs/common';
import type { Request } from 'express';
import { CurrentUser, Public } from '@nestjs/authentication';
import { Throttle } from '@nestjs/throttler';
import { z } from 'zod';
import { base64Bytes, toBase64 } from '../common/base64.js';
import type { Prisma } from '../generated/prisma/client.js';
import { PrismaService } from '../prisma/prisma.service.js';
import { AdminAccess } from '../admin/admin-access.service.js';
import { AdminModule } from '../admin/admin.controller.js';
import { LEARN_CONTENT } from './learn-content.js';
import { learnContentSchema, type LearnContentDoc } from './learn-content.schema.js';

/** El progreso viaja sellado para el propio usuario; 16 KB alcanzan para miles de artículos. */
export const learningProgressSchema = z.object({ sealed: base64Bytes({ min: 48, max: 16 * 1024 }) });
type LearningProgressInput = z.infer<typeof learningProgressSchema>;

/**
 * Progreso de Aprende sincronizado entre dispositivos. El servidor solo guarda y devuelve un
 * blob sellado que no puede abrir (no sabe qué artículos completó la persona).
 */
@Controller('me/learning')
export class LearningController {
  constructor(private readonly prisma: PrismaService) {}

  @Get()
  async get(@CurrentUser('id') userId: string) {
    const row = await this.prisma.learningProgress.findUnique({ where: { userId } });
    return { sealed: row ? toBase64(row.sealed) : null, updatedAt: row?.updatedAt ?? null };
  }

  @Put()
  @HttpCode(204)
  @Throttle({ default: { ttl: 60_000, limit: 30 } })
  async put(@CurrentUser('id') userId: string, @Body({ schema: learningProgressSchema }) body: LearningProgressInput) {
    const sealed = new Uint8Array(body.sealed);
    await this.prisma.learningProgress.upsert({ where: { userId }, create: { userId, sealed }, update: { sealed } });
  }
}

/** Progreso en claro (los artículos son de dominio público): lista de slugs completados. */
export const learningCompletedSchema = z.object({ completed: z.array(z.string().min(1).max(100).regex(/^[a-z0-9-]+$/)).max(500) });
type LearningCompletedInput = z.infer<typeof learningCompletedSchema>;

@Controller('me/learning/completed')
export class LearningCompletedController {
  constructor(private readonly prisma: PrismaService) {}

  @Get()
  async get(@CurrentUser('id') userId: string) {
    const rows = await this.prisma.learningCompletion.findMany({ where: { userId }, orderBy: { slug: 'asc' } });
    return { completed: rows.map((r) => r.slug) };
  }

  /** Une lo enviado con lo guardado (el progreso solo crece) y devuelve la unión. */
  @Put()
  @Throttle({ default: { ttl: 60_000, limit: 30 } })
  async put(@CurrentUser('id') userId: string, @Body({ schema: learningCompletedSchema }) body: LearningCompletedInput) {
    const slugs = [...new Set(body.completed)];
    if (slugs.length) await this.prisma.learningCompletion.createMany({ data: slugs.map((slug) => ({ userId, slug })), skipDuplicates: true });
    return this.get(userId);
  }
}

/** Contenido de Aprende (artículos, quizzes y consejos), público. La base de datos manda; sin fila, el incluido en el código. */
@Public()
@Controller('learn')
export class LearnContentController {
  constructor(private readonly prisma: PrismaService) {}

  @Get('content')
  @Header('Cache-Control', 'public, max-age=300')
  async content() {
    const row = await this.prisma.learnContent.findUnique({ where: { id: 1 } });
    return row?.data ?? LEARN_CONTENT;
  }
}

/** Edición del contenido sin desplegar: requiere el token de operador (ADMIN_TOKEN) o una sesión de operador del panel; si no, 404. */
@Public()
@Controller('admin/learn')
export class LearnAdminController {
  constructor(
    private readonly prisma: PrismaService,
    private readonly access: AdminAccess,
  ) {}

  @Put('content')
  @HttpCode(200)
  @Throttle({ default: { ttl: 60_000, limit: 10 } })
  async put(@Req() req: Request, @Body({ schema: learnContentSchema }) body: LearnContentDoc) {
    if (!(await this.access.authorize(req))) throw new NotFoundException();
    const data = body as unknown as Prisma.InputJsonValue;
    await this.prisma.learnContent.upsert({ where: { id: 1 }, create: { id: 1, data }, update: { data }  });
    return { articles: body.articles.length, quizzes: Object.keys(body.quizzes).length };
  }
}

@Module({ imports: [AdminModule], controllers: [LearningController, LearningCompletedController, LearnContentController, LearnAdminController] })
export class LearningModule {}
