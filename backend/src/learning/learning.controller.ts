import { Body, Controller, Get, HttpCode, Module, Put } from '@nestjs/common';
import { CurrentUser } from '@nestjs/authentication';
import { Throttle } from '@nestjs/throttler';
import { z } from 'zod';
import { base64Bytes, toBase64 } from '../common/base64.js';
import { PrismaService } from '../prisma/prisma.service.js';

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

@Module({ controllers: [LearningController] })
export class LearningModule {}
