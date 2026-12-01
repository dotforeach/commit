-- CreateEnum
CREATE TYPE "MessageKind" AS ENUM ('HOUSEHOLD', 'DIRECT');

-- AlterTable
ALTER TABLE "household_invitations" ADD COLUMN     "invitedUserId" UUID;

-- AlterTable
ALTER TABLE "users" ADD COLUMN     "discoverable" BOOLEAN NOT NULL DEFAULT true,
ADD COLUMN     "username" CITEXT;

-- CreateTable
CREATE TABLE "messages" (
    "id" UUID NOT NULL,
    "householdId" UUID NOT NULL,
    "kind" "MessageKind" NOT NULL,
    "senderId" UUID NOT NULL,
    "recipientId" UUID,
    "payload" BYTEA NOT NULL,
    "keyVersion" INTEGER,
    "createdAt" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "messages_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE "conversation_reads" (
    "userId" UUID NOT NULL,
    "householdId" UUID NOT NULL,
    "conversation" TEXT NOT NULL,
    "lastReadAt" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "conversation_reads_pkey" PRIMARY KEY ("userId","householdId","conversation")
);

-- CreateIndex
CREATE INDEX "messages_householdId_kind_createdAt_idx" ON "messages"("householdId", "kind", "createdAt" DESC);

-- CreateIndex
CREATE INDEX "messages_householdId_senderId_recipientId_createdAt_idx" ON "messages"("householdId", "senderId", "recipientId", "createdAt" DESC);

-- CreateIndex
CREATE INDEX "household_invitations_invitedUserId_idx" ON "household_invitations"("invitedUserId");

-- CreateIndex
CREATE UNIQUE INDEX "users_username_key" ON "users"("username");

-- AddForeignKey
ALTER TABLE "household_invitations" ADD CONSTRAINT "household_invitations_invitedUserId_fkey" FOREIGN KEY ("invitedUserId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "messages" ADD CONSTRAINT "messages_householdId_fkey" FOREIGN KEY ("householdId") REFERENCES "households"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "messages" ADD CONSTRAINT "messages_senderId_fkey" FOREIGN KEY ("senderId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "messages" ADD CONSTRAINT "messages_recipientId_fkey" FOREIGN KEY ("recipientId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "conversation_reads" ADD CONSTRAINT "conversation_reads_userId_fkey" FOREIGN KEY ("userId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- AddForeignKey
ALTER TABLE "conversation_reads" ADD CONSTRAINT "conversation_reads_householdId_fkey" FOREIGN KEY ("householdId") REFERENCES "households"("id") ON DELETE CASCADE ON UPDATE CASCADE;


-- Formato del nombre de usuario (también se valida en la API)
ALTER TABLE "users" ADD CONSTRAINT "users_username_format" CHECK ("username" IS NULL OR "username"::text ~ '^[a-z0-9_.]{3,20}$');

-- Coherencia del tipo de mensaje: privado con destinatario; del hogar con versión de clave
ALTER TABLE "messages" ADD CONSTRAINT "messages_kind_shape" CHECK (
  ("kind" = 'DIRECT' AND "recipientId" IS NOT NULL AND "keyVersion" IS NULL) OR
  ("kind" = 'HOUSEHOLD' AND "recipientId" IS NULL AND "keyVersion" IS NOT NULL)
);
