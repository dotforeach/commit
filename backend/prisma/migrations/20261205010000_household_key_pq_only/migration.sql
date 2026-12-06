-- Versión de clave de hogar que nunca estuvo envuelta solo con X25519 (rotación poscuántica).
ALTER TABLE "household_keys" ADD COLUMN "pqOnly" BOOLEAN NOT NULL DEFAULT false;
