/** Contratos con el backend (hasta generar el cliente desde OpenAPI). Bytes = base64 estándar. */

export interface TokenResponse {
  accessToken: string;
  expiresIn: number;
}

export interface MeResponse {
  user: {
    id: string;
    email: string;
    displayName: string;
    username: string | null;
    discoverable: boolean;
    locale: string;
    timezone: string;
    defaultHouseholdId: string | null;
    onboardingStep: number;
    onboardingCompletedAt: string | null;
    emailVerifiedAt: string | null;
  };
  keys: {
    keyVersion: number;
    publicKey: string;
    signingPublicKey: string;
    encryptedPrivateKeys: string;
    kdfSalt: string;
    kdfParams: { alg: 'argon2id13'; opsLimit: number; memLimit: number };
    recoveryEncryptedKeys: string;
    recoveryKdfSalt: string;
    /** Poscuántico (X-Wing): nulos hasta que la persona migra. */
    pqPublicKey: string | null;
    pqPublicKeySignature: string | null;
    pqEncryptedSeed: string | null;
    /** Con la semilla también sellada con la frase, la migración está completa. */
    pqRecoveryEncryptedSeed: string | null;
  };
  households: MeHousehold[];
}

export interface MeHousehold {
  id: string;
  baseCurrency: string;
  isPersonal: boolean;
  currentKeyVersion: number;
  /** La versión actual nunca estuvo envuelta solo con X25519 (si no, y todos migraron, se rota). */
  currentKeyPqOnly: boolean;
  usdRateType: string;
  payload: string;
  keyVersion: number;
  role: 'OWNER' | 'ADMIN' | 'MEMBER' | 'VIEWER';
  status: 'PENDING_KEY' | 'ACTIVE';
  memberKeys: {
    version: number;
    userKeyVersion: number;
    /** Sealed box X25519 (clásico): se borra al completar la migración poscuántica. */
    wrappedKey: string | null;
    signature: string | null;
    /** X-Wing (poscuántico). */
    wrappedKeyPq: string | null;
    signaturePq: string | null;
    wrappedById: string;
    wrappedBySigningPublicKey: string | null;
  }[];
}

/** Contenido cifrado del payload de un hogar. */
export interface HouseholdPayload {
  name: string;
  financialLevel: string;
}

import type { RequestBody } from './api-contract';

/** Cuerpo de POST /api/auth/register, generado desde el OpenAPI del backend. */
export type RegisterRequest = RequestBody<'/api/auth/register', 'post'>;
