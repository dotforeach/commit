-- Plan Emprendedor
ALTER TYPE "SubscriptionPlan" ADD VALUE 'BUSINESS_MONTHLY';
ALTER TYPE "SubscriptionPlan" ADD VALUE 'BUSINESS_YEARLY';

CREATE TYPE "BusinessDocKind" AS ENUM ('QUOTE', 'INVOICE');
CREATE TYPE "BusinessDocStatus" AS ENUM ('DRAFT', 'SENT', 'ACCEPTED', 'REJECTED', 'PAID', 'VOID');

CREATE TABLE "business_clients" (
    "id" UUID NOT NULL,
    "householdId" UUID NOT NULL,
    "isIssuer" BOOLEAN NOT NULL DEFAULT false,
    "payload" BYTEA NOT NULL,
    "keyVersion" INTEGER NOT NULL,
    "revision" BIGINT NOT NULL DEFAULT 0,
    "createdAt" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMPTZ NOT NULL,
    "deletedAt" TIMESTAMPTZ,

    CONSTRAINT "business_clients_pkey" PRIMARY KEY ("id")
);

CREATE TABLE "business_documents" (
    "id" UUID NOT NULL,
    "householdId" UUID NOT NULL,
    "clientId" UUID,
    "kind" "BusinessDocKind" NOT NULL,
    "status" "BusinessDocStatus" NOT NULL DEFAULT 'DRAFT',
    "number" INTEGER,
    "issueDate" DATE NOT NULL,
    "dueDate" DATE,
    "currency" VARCHAR(10) NOT NULL,
    "payload" BYTEA NOT NULL,
    "keyVersion" INTEGER NOT NULL,
    "revision" BIGINT NOT NULL DEFAULT 0,
    "createdAt" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,
    "updatedAt" TIMESTAMPTZ NOT NULL,
    "deletedAt" TIMESTAMPTZ,

    CONSTRAINT "business_documents_pkey" PRIMARY KEY ("id"),
    -- Un borrador no tiene número; todo lo emitido sí
    CONSTRAINT "business_documents_number_issued" CHECK (("status" = 'DRAFT' AND "number" IS NULL) OR ("status" <> 'DRAFT' AND "number" IS NOT NULL))
);

CREATE TABLE "business_counters" (
    "householdId" UUID NOT NULL,
    "kind" "BusinessDocKind" NOT NULL,
    "next" INTEGER NOT NULL DEFAULT 1,

    CONSTRAINT "business_counters_pkey" PRIMARY KEY ("householdId", "kind")
);

CREATE UNIQUE INDEX "business_documents_householdId_kind_number_key" ON "business_documents"("householdId", "kind", "number");
CREATE INDEX "business_clients_householdId_revision_idx" ON "business_clients"("householdId", "revision");
CREATE INDEX "business_documents_householdId_revision_idx" ON "business_documents"("householdId", "revision");

ALTER TABLE "business_clients" ADD CONSTRAINT "business_clients_householdId_fkey" FOREIGN KEY ("householdId") REFERENCES "households"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "business_documents" ADD CONSTRAINT "business_documents_householdId_fkey" FOREIGN KEY ("householdId") REFERENCES "households"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "business_documents" ADD CONSTRAINT "business_documents_clientId_fkey" FOREIGN KEY ("clientId") REFERENCES "business_clients"("id") ON DELETE SET NULL ON UPDATE CASCADE;
ALTER TABLE "business_counters" ADD CONSTRAINT "business_counters_householdId_fkey" FOREIGN KEY ("householdId") REFERENCES "households"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- Sincronización: toda tabla con `revision` necesita el trigger
CREATE TRIGGER "business_clients_sync_revision" BEFORE INSERT OR UPDATE ON "business_clients" FOR EACH ROW EXECUTE FUNCTION set_sync_revision();
CREATE TRIGGER "business_documents_sync_revision" BEFORE INSERT OR UPDATE ON "business_documents" FOR EACH ROW EXECUTE FUNCTION set_sync_revision();
