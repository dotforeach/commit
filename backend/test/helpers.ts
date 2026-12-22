import { generateKeyPairSync, randomBytes, randomUUID, sign, type KeyObject } from 'node:crypto';
import type { INestApplication } from '@nestjs/common';
import { StandardSchemaValidationPipe } from '@nestjs/common';
import { PasswordHasher } from '@nestjs/authentication';
import type { NestExpressApplication } from '@nestjs/platform-express';
import { Test } from '@nestjs/testing';
import cookieParser from 'cookie-parser';
import { AppModule } from '../src/app.module.js';
import { memberKeyPqSignedMessage, memberKeySignedMessage, pqKeySignedMessage } from '../src/auth/member-key-signature.js';

type MemberKeyBody = { wrappedKey?: string; signature?: string; wrappedKeyPq?: string; signaturePq?: string };

export const b64 = (bytes: Uint8Array) => Buffer.from(bytes).toString('base64');

/** Arma un registro válido como lo haría el navegador (con bytes aleatorios en lugar de cifrado real). */
/** Tamaños poscuánticos (X-Wing): el servidor valida largo y firmas, nunca el contenido. */
export const PQ = { publicKey: 1216, wrap: 1 + 1120 + 1 + 24 + 32 + 16, seed: 1 + 24 + 32 + 16 };

/** Envoltorio poscuántico (contenido al azar) firmado con el formato v2. */
export function pqWrap(signer: KeyObject, householdId: string, version: number, userId: string) {
  const wrappedKeyPq = randomBytes(PQ.wrap);
  return { wrappedKeyPq: b64(wrappedKeyPq), signaturePq: b64(sign(null, memberKeyPqSignedMessage(householdId, version, userId, wrappedKeyPq), signer)) };
}

/** Clave X-Wing (al azar) firmada por la Ed25519 de la persona. */
export function pqKey(signer: KeyObject, userId: string, keyVersion = 1) {
  const pqPublicKey = randomBytes(PQ.publicKey);
  return { pqPublicKey, pqPublicKeySignature: sign(null, pqKeySignedMessage(userId, keyVersion, pqPublicKey), signer) };
}

/** Registro; con `pq`, la cuenta nace poscuántica completa (solo envoltorio X-Wing). */
export function buildRegistration(email = `test-${randomUUID()}@example.com`, opts: { pq?: boolean } = {}) {
  const userId = randomUUID();
  const householdId = randomUUID();
  const { publicKey, privateKey } = generateKeyPairSync('ed25519');
  const rawSigningPublicKey = Buffer.from(publicKey.export({ format: 'jwk' }).x!, 'base64url');
  const wrappedKey = randomBytes(80);
  const signature = sign(null, memberKeySignedMessage(householdId, 1, userId, wrappedKey), privateKey);
  const parentId = randomUUID();

  return {
    signingPrivateKey: privateKey,
    userId,
    email,
    password: 'contraseña-de-login-larga',
    displayName: 'Persona de prueba',
    keys: {
      publicKey: b64(randomBytes(32)),
      signingPublicKey: b64(rawSigningPublicKey),
      encryptedPrivateKeys: b64(randomBytes(160)),
      kdfSalt: b64(randomBytes(16)),
      kdfParams: { alg: 'argon2id13', opsLimit: 3, memLimit: 128 * 1024 * 1024 },
      recoveryEncryptedKeys: b64(randomBytes(160)),
      recoveryKdfSalt: b64(randomBytes(16)),
      ...(opts.pq
        ? (() => {
            const k = pqKey(privateKey, userId);
            return {
              pq: {
                pqPublicKey: b64(k.pqPublicKey),
                pqPublicKeySignature: b64(k.pqPublicKeySignature),
                pqEncryptedSeed: b64(randomBytes(PQ.seed)),
                pqRecoveryEncryptedSeed: b64(randomBytes(PQ.seed)),
              },
            };
          })()
        : {}),
    },
    household: {
      id: householdId,
      baseCurrency: 'ARS',
      payload: b64(randomBytes(80)),
      memberKey: (opts.pq ? pqWrap(privateKey, householdId, 1, userId) : { wrappedKey: b64(wrappedKey), signature: b64(signature) }) as MemberKeyBody,
    },
    categories: [
      { id: parentId, parentId: null, kind: 'EXPENSE', budgetGroup: 'NEEDS', systemKey: 'housing', payload: b64(randomBytes(60)) },
      { id: randomUUID(), parentId, kind: 'EXPENSE', budgetGroup: 'NEEDS', systemKey: 'housing.rent', payload: b64(randomBytes(60)) },
      { id: randomUUID(), parentId: null, kind: 'INCOME', budgetGroup: null, systemKey: 'income.salary', payload: b64(randomBytes(60)) },
    ],
  };
}

/** App de test con la misma configuración que main.ts y un hash de contraseña rápido. */
export async function createTestApp(configure?: (b: ReturnType<typeof Test.createTestingModule>) => ReturnType<typeof Test.createTestingModule>): Promise<INestApplication> {
  let builder = Test.createTestingModule({ imports: [AppModule] });
  if (configure) builder = configure(builder);
  const moduleRef = await builder.overrideProvider(PasswordHasher).useValue(new PasswordHasher({ logN: 10 })).compile();
  const app = moduleRef.createNestApplication<NestExpressApplication>({ rawBody: true });
  app.useBodyParser('json', { limit: '2mb' });
  app.use(cookieParser());
  app.useGlobalPipes(new StandardSchemaValidationPipe());
  app.setGlobalPrefix('api', { exclude: ['health', 'ready'] });
  await app.init();
  return app;
}
