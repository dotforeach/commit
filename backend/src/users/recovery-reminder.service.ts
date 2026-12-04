import { Injectable, Logger } from '@nestjs/common';
import { AppMailer } from '../mail/app-mailer.js';
import { PrismaService } from '../prisma/prisma.service.js';

/** Días después del registro en que se recuerda guardar la frase de recuperación. */
export const RECOVERY_REMINDER_AFTER_DAYS = 7;
const BATCH = 200;

/**
 * Recordatorio único de guardar la frase de recuperación. El correo NUNCA incluye la frase
 * (el servidor no la conoce): solo invita a generar una nueva en Ajustes si no la encuentra.
 */
@Injectable()
export class RecoveryReminderService {
  private readonly logger = new Logger(RecoveryReminderService.name);

  constructor(
    private readonly prisma: PrismaService,
    private readonly mailer: AppMailer,
  ) {}

  /**
   * Reclama a quienes corresponde en una sola sentencia (SKIP LOCKED: dos instancias nunca toman
   * al mismo) y les envía el correo. Se marca antes de enviar: un fallo de correo no lo repite.
   */
  async sendDue(now = new Date()): Promise<number> {
    const cutoff = new Date(now.getTime() - RECOVERY_REMINDER_AFTER_DAYS * 86_400_000);
    const due = await this.prisma.$queryRaw<{ email: string; displayName: string }[]>`
      UPDATE users SET "recoveryReminderSentAt" = ${now}
      WHERE id IN (
        SELECT id FROM users
        WHERE "recoveryReminderSentAt" IS NULL AND "deletedAt" IS NULL
          AND "emailVerifiedAt" IS NOT NULL AND "createdAt" <= ${cutoff}
        ORDER BY "createdAt"
        LIMIT ${BATCH}
        FOR UPDATE SKIP LOCKED
      )
      RETURNING email, "displayName"`;
    for (const user of due) await this.mailer.recoveryReminder(user);
    if (due.length) this.logger.log(`Recordatorios de frase enviados: ${due.length}`);
    return due.length;
  }
}
