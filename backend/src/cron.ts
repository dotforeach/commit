/**
 * Tareas programadas de una sola pasada, para correr fuera del servidor HTTP
 * (Azure Container Apps Jobs con cron, cuando el backend escala a cero).
 *   node dist/cron.js reminders   → dispara los recordatorios vencidos
 *   node dist/cron.js rates       → actualiza las cotizaciones públicas
 *   node dist/cron.js recovery-reminders → recuerda guardar la frase de recuperación (una vez, sin la frase)
 * Solo usa PostgreSQL (no Redis ni colas). Termina con código 0 si todo salió bien.
 */
import { ConsoleLogger, type INestApplicationContext, Logger, Module } from '@nestjs/common';
import { ConfigModule } from '@nestjs/config';
import { NestFactory } from '@nestjs/core';
import { envSchema } from './config/env.schema.js';
import { AppMailModule } from './mail/app-mail.module.js';
import { PushService } from './notifications/push.service.js';
import { RemindersService } from './notifications/reminders.service.js';
import { PrismaModule } from './prisma/prisma.module.js';
import { RateSources } from './rates/rate-sources.js';
import { RatesService } from './rates/rates.service.js';
import { RecoveryReminderService } from './users/recovery-reminder.service.js';

@Module({
  imports: [ConfigModule.forRoot({ isGlobal: true, validationSchema: envSchema }), PrismaModule, AppMailModule],
  providers: [PushService, RemindersService, RateSources, RatesService, RecoveryReminderService],
})
export class CronModule {}

type CronTask = (app: INestApplicationContext) => Promise<Record<string, number>>;

export const CRON_TASKS: Record<string, CronTask> = {
  reminders: async (app) => ({ fired: await app.get(RemindersService).fireDue() }),
  rates: async (app) => ({ saved: await app.get(RatesService).refresh() }),
  'recovery-reminders': async (app) => ({ sent: await app.get(RecoveryReminderService).sendDue() }),
};

export async function runCron(task: string): Promise<Record<string, number>> {
  const run = Object.hasOwn(CRON_TASKS, task) ? CRON_TASKS[task] : undefined;
  if (!run) throw new Error(`Tarea desconocida: "${task}" (usa: ${Object.keys(CRON_TASKS).join(', ')})`);
  const app = await NestFactory.createApplicationContext(CronModule, {
    logger: new ConsoleLogger({ json: process.env.NODE_ENV === 'production', logLevels: ['log', 'warn', 'error', 'fatal'] }),
  });
  try {
    return await run(app);
  } finally {
    await app.close();
  }
}

// Ejecutado como script (no al importarlo desde los tests)
if (import.meta.url === `file://${process.argv[1]}`) {
  const task = process.argv[2] ?? '';
  try {
    const result = await runCron(task);
    new Logger('Cron').log(`${task}: ${JSON.stringify(result)}`);
    process.exit(0);
  } catch (err) {
    new Logger('Cron').error(`${task}: ${(err as Error).message}`);
    process.exit(1);
  }
}
