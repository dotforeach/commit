-- Clave de cada conversación privada, envuelta con X-Wing para cada participante.
-- CreateTable
CREATE TABLE "direct_keys" (
    "householdId" UUID NOT NULL,
    "userId" UUID NOT NULL,
    "peerId" UUID NOT NULL,
    "wrappedKeyPq" BYTEA NOT NULL,
    "signaturePq" BYTEA NOT NULL,
    "createdById" UUID NOT NULL,
    "createdAt" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "direct_keys_pkey" PRIMARY KEY ("householdId","userId","peerId")
);

-- AddForeignKey
ALTER TABLE "direct_keys" ADD CONSTRAINT "direct_keys_householdId_fkey" FOREIGN KEY ("householdId") REFERENCES "households"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "direct_keys" ADD CONSTRAINT "direct_keys_userId_fkey" FOREIGN KEY ("userId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "direct_keys" ADD CONSTRAINT "direct_keys_peerId_fkey" FOREIGN KEY ("peerId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "direct_keys" ADD CONSTRAINT "direct_keys_createdById_fkey" FOREIGN KEY ("createdById") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

