import { BadRequestException } from '@nestjs/common';
import { z } from 'zod';
import { memberKeyPqSignedMessage, memberKeySignedMessage, verifyEd25519 } from '../auth/member-key-signature.js';
import { base64Bytes } from '../common/base64.js';
import type { PrismaService } from '../prisma/prisma.service.js';

/** Sealed box X25519 de una clave de 32 bytes. */
export const LEGACY_WRAP_BYTES = 32 + 48;
/** formato(1) ‖ ct X-Wing(1120) ‖ AEAD: versión(1) ‖ nonce(24) ‖ clave(32) ‖ tag(16). */
export const PQ_WRAP_BYTES = 1 + 1120 + 1 + 24 + 32 + 16;
export const PQ_PUBLIC_KEY_BYTES = 1216;

/** Uno o los dos formatos de envoltorio, cada uno con su firma. */
export const wrapFields = {
  wrappedKey: base64Bytes({ exact: LEGACY_WRAP_BYTES }).optional(),
  signature: base64Bytes({ exact: 64 }).optional(),
  wrappedKeyPq: base64Bytes({ exact: PQ_WRAP_BYTES }).optional(),
  signaturePq: base64Bytes({ exact: 64 }).optional(),
};
export const wrapRefine = <T extends { wrappedKey?: Buffer; signature?: Buffer; wrappedKeyPq?: Buffer; signaturePq?: Buffer }>(v: T) =>
  !!v.wrappedKey === !!v.signature && !!v.wrappedKeyPq === !!v.signaturePq && (!!v.wrappedKey || !!v.wrappedKeyPq);
export const wrapRefineMessage = 'Cada envoltorio va con su firma, y al menos uno';

type Bytes = Buffer<ArrayBuffer>;
export type Wrap = { wrappedKey?: Bytes; signature?: Bytes; wrappedKeyPq?: Bytes; signaturePq?: Bytes };

/** Estado poscuántico de quien recibe la clave. */
export type RecipientPq = { pqPublicKey: Uint8Array | null; pqRecoveryEncryptedSeed: Uint8Array | null };

/**
 * Qué formatos exige cada destinatario:
 * - sin clave X-Wing: solo el viejo (todavía no migró);
 * - con clave X-Wing pero sin la semilla sellada con la frase: los dos (si recupera con la frase,
 *   solo tendrá X25519);
 * - completo: solo el poscuántico (el viejo, si llega, se descarta).
 * Verifica las firmas con la Ed25519 de quien envolvió y devuelve las columnas a guardar.
 */
export function checkWrap(args: { householdId: string; version: number; userId: string; recipient: RecipientPq; signerSigningPublicKey: Uint8Array; wrap: Wrap }) {
  const { householdId, version, userId, recipient, wrap } = args;
  const complete = !!recipient.pqRecoveryEncryptedSeed;
  const hasPq = !!recipient.pqPublicKey;
  if (!hasPq && wrap.wrappedKeyPq) throw new BadRequestException('Esa persona todavía no tiene clave poscuántica');
  if (hasPq && !wrap.wrappedKeyPq) throw new BadRequestException('Esa persona necesita el envoltorio poscuántico');
  if (!complete && !wrap.wrappedKey) throw new BadRequestException('Esa persona necesita también el envoltorio clásico');
  const legacy = complete ? null : { wrappedKey: wrap.wrappedKey!, signature: wrap.signature! };
  if (legacy && !verifyEd25519(args.signerSigningPublicKey, memberKeySignedMessage(householdId, version, userId, legacy.wrappedKey), legacy.signature)) {
    throw new BadRequestException('Firma inválida');
  }
  if (wrap.wrappedKeyPq && !verifyEd25519(args.signerSigningPublicKey, memberKeyPqSignedMessage(householdId, version, userId, wrap.wrappedKeyPq), wrap.signaturePq!)) {
    throw new BadRequestException('Firma inválida');
  }
  return {
    wrappedKey: legacy?.wrappedKey ?? null,
    signature: legacy?.signature ?? null,
    wrappedKeyPq: wrap.wrappedKeyPq ?? null,
    signaturePq: wrap.signaturePq ?? null,
  };
}

/**
 * Cierra la migración poscuántica de una persona: si ya tiene la semilla sellada con la frase y
 * todas sus claves de hogar en el formato nuevo, se borran los envoltorios viejos (X25519).
 */
export async function finalizePq(prisma: Pick<PrismaService, 'userKeys' | 'householdMemberKey'>, userId: string): Promise<boolean> {
  const keys = await prisma.userKeys.findUnique({ where: { userId }, select: { pqRecoveryEncryptedSeed: true } });
  if (!keys?.pqRecoveryEncryptedSeed) return false;
  const missing = await prisma.householdMemberKey.count({ where: { userId, wrappedKeyPq: null } });
  if (missing > 0) return false;
  await prisma.householdMemberKey.updateMany({ where: { userId, wrappedKey: { not: null } }, data: { wrappedKey: null, signature: null } });
  return true;
}

export const pqKeysSchema = z.object({
  pqPublicKey: base64Bytes({ exact: PQ_PUBLIC_KEY_BYTES }),
  pqPublicKeySignature: base64Bytes({ exact: 64 }),
  pqEncryptedSeed: base64Bytes({ exact: 1 + 24 + 32 + 16 }),
});
export const pqSealedSeed = base64Bytes({ exact: 1 + 24 + 32 + 16 });
