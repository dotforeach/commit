-- Cifrado poscuántico híbrido (X-Wing). Ver docs/arquitectura-cifrado.md.
ALTER TABLE "user_keys"
  ADD COLUMN "pqPublicKey" BYTEA,
  ADD COLUMN "pqPublicKeySignature" BYTEA,
  ADD COLUMN "pqEncryptedSeed" BYTEA,
  ADD COLUMN "pqRecoveryEncryptedSeed" BYTEA;

-- La clave pública, su firma y la semilla sellada con la clave de descifrado van juntas;
-- la sellada con la frase solo puede existir si existe la clave.
ALTER TABLE "user_keys" ADD CONSTRAINT "user_keys_pq_complete" CHECK (
  ("pqPublicKey" IS NULL AND "pqPublicKeySignature" IS NULL AND "pqEncryptedSeed" IS NULL AND "pqRecoveryEncryptedSeed" IS NULL)
  OR ("pqPublicKey" IS NOT NULL AND "pqPublicKeySignature" IS NOT NULL AND "pqEncryptedSeed" IS NOT NULL)
);

ALTER TABLE "household_member_keys"
  ALTER COLUMN "wrappedKey" DROP NOT NULL,
  ALTER COLUMN "signature" DROP NOT NULL,
  ADD COLUMN "wrappedKeyPq" BYTEA,
  ADD COLUMN "signaturePq" BYTEA;

-- Cada envoltorio va con su firma, y al menos uno de los dos formatos existe.
ALTER TABLE "household_member_keys" ADD CONSTRAINT "household_member_keys_wrap_present" CHECK (
  (("wrappedKey" IS NULL) = ("signature" IS NULL))
  AND (("wrappedKeyPq" IS NULL) = ("signaturePq" IS NULL))
  AND ("wrappedKey" IS NOT NULL OR "wrappedKeyPq" IS NOT NULL)
);
