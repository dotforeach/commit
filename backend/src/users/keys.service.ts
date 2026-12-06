import { BadRequestException, ConflictException, ForbiddenException, Injectable, NotFoundException } from '@nestjs/common';
import { pqKeySignedMessage, verifyEd25519 } from '../auth/member-key-signature.js';
import { checkWrap, finalizePq } from '../households/member-key-wraps.js';
import { AppMailer } from '../mail/app-mailer.js';
import { PrismaService } from '../prisma/prisma.service.js';
import { keyUpdateSignedMessage } from './key-update-signature.js';
import type { RewrapOwnInput, UpdateKeysInput } from './keys.schemas.js';

@Injectable()
export class KeysService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly mailer: AppMailer,
  ) {}

  /**
   * Reemplaza las claves privadas cifradas y/o publica la clave poscuántica. Exige una firma con
   * la clave privada del usuario: con solo la contraseña de ingreso no se pueden pisar (no hay
   * forma de dejar a alguien sin sus datos).
   */
  async update(userId: string, input: UpdateKeysInput): Promise<{ pqComplete: boolean }> {
    const keys = await this.prisma.userKeys.findUnique({ where: { userId } });
    if (!keys) throw new NotFoundException();
    if (keys.keyVersion !== input.keyVersion) throw new ConflictException('Las claves cambiaron; recarga');

    const pqFields = {
      pqPublicKey: input.pqPublicKey,
      pqPublicKeySignature: input.pqPublicKeySignature,
      pqEncryptedSeed: input.pqEncryptedSeed,
      pqRecoveryEncryptedSeed: input.pqRecoveryEncryptedSeed,
    };
    const message = keyUpdateSignedMessage(userId, input.keyVersion, { ...input.passphrase, ...input.recovery, ...pqFields });
    if (!verifyEd25519(keys.signingPublicKey, message, input.signature)) {
      throw new ForbiddenException('Firma inválida');
    }

    // Reglas poscuánticas: nadie se queda con una semilla que ya no puede abrir.
    const replacing = !!input.pqPublicKey;
    if (replacing) {
      if (!verifyEd25519(keys.signingPublicKey, pqKeySignedMessage(userId, input.keyVersion, input.pqPublicKey!), input.pqPublicKeySignature!)) {
        throw new BadRequestException('La firma de la clave poscuántica no es válida');
      }
      if (!input.pqEncryptedSeed) throw new BadRequestException('Falta la semilla poscuántica sellada con la clave de descifrado');
      // Con la migración completa (semilla también sellada con la frase) la clave ya no se reemplaza
      if (keys.pqRecoveryEncryptedSeed) throw new ConflictException('La clave poscuántica ya está activa');
    }
    const finalPq = input.pqPublicKey ?? keys.pqPublicKey;
    if (!finalPq && (input.pqEncryptedSeed || input.pqRecoveryEncryptedSeed)) throw new BadRequestException('Todavía no hay clave poscuántica');
    if (finalPq && input.passphrase && !input.pqEncryptedSeed) throw new BadRequestException('Hay que volver a sellar la semilla poscuántica con la clave nueva');
    if (finalPq && input.recovery && !input.pqRecoveryEncryptedSeed) throw new BadRequestException('Hay que volver a sellar la semilla poscuántica con la frase nueva');

    await this.prisma.$transaction(async (tx) => {
      const { count } = await tx.userKeys.updateMany({
        where: { userId, keyVersion: input.keyVersion },
        data: {
          ...input.passphrase,
          ...input.recovery,
          ...(replacing ? { pqPublicKey: input.pqPublicKey, pqPublicKeySignature: input.pqPublicKeySignature, pqRecoveryEncryptedSeed: null } : {}),
          ...(input.pqEncryptedSeed ? { pqEncryptedSeed: input.pqEncryptedSeed } : {}),
          ...(input.pqRecoveryEncryptedSeed ? { pqRecoveryEncryptedSeed: input.pqRecoveryEncryptedSeed } : {}),
        },
      });
      if (count === 0) throw new ConflictException('Las claves cambiaron; recarga');
      // Los envoltorios poscuánticos de una clave reemplazada ya no se pueden abrir
      if (replacing && keys.pqPublicKey) {
        await tx.householdMemberKey.updateMany({ where: { userId }, data: { wrappedKeyPq: null, signaturePq: null } });
      }
    });
    const pqComplete = await finalizePq(this.prisma, userId);

    // Con una frase nueva ya no hace falta recordarle que guarde la anterior
    if (input.recovery) {
      await this.prisma.user.updateMany({ where: { id: userId, recoveryReminderSentAt: null }, data: { recoveryReminderSentAt: new Date() } });
    }
    // Aviso por correo (no incluye ningún dato de las claves)
    const user = await this.prisma.user.findUnique({ where: { id: userId }, select: { email: true, displayName: true } });
    if (user && input.passphrase) await this.mailer.passphraseChanged(user);
    if (user && input.recovery) await this.mailer.recoveryPhraseChanged(user);
    return { pqComplete };
  }

  /**
   * Migración: la persona vuelve a envolver las claves de hogar que ya tiene, para sí misma y
   * firmadas por ella, en el formato que le corresponde. Si con eso completa la migración, se
   * borran sus envoltorios viejos.
   */
  async rewrapOwn(userId: string, input: RewrapOwnInput): Promise<{ pqComplete: boolean }> {
    const keys = await this.prisma.userKeys.findUnique({ where: { userId } });
    if (!keys) throw new NotFoundException();
    const rows = input.items.map((item) => ({
      householdId: item.householdId,
      version: item.version,
      data: checkWrap({ householdId: item.householdId, version: item.version, userId, recipient: keys, signerSigningPublicKey: keys.signingPublicKey, wrap: item }),
    }));
    await this.prisma.$transaction(async (tx) => {
      const active = new Set(
        (await tx.householdMember.findMany({ where: { userId, status: 'ACTIVE', householdId: { in: rows.map((r) => r.householdId) } }, select: { householdId: true } })).map((m) => m.householdId),
      );
      for (const r of rows) {
        if (!active.has(r.householdId)) throw new NotFoundException('Esa clave de hogar no existe o ya no eres miembro');
        const { count } = await tx.householdMemberKey.updateMany({
          where: { householdId: r.householdId, version: r.version, userId },
          data: { ...r.data, wrappedById: userId, userKeyVersion: keys.keyVersion },
        });
        if (count === 0) throw new NotFoundException('Esa clave de hogar no existe o ya no eres miembro');
      }
    });
    return { pqComplete: await finalizePq(this.prisma, userId) };
  }
}
