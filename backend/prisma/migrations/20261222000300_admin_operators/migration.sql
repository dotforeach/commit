-- Operadores del panel /api/admin: usuario y contraseña propios + TOTP
ALTER TABLE "users" ADD COLUMN "isOperator" BOOLEAN NOT NULL DEFAULT false,
ADD COLUMN "totpSecret" BYTEA,
ADD COLUMN "totpEnabledAt" TIMESTAMPTZ,
ADD COLUMN "totpLastStep" INTEGER;
