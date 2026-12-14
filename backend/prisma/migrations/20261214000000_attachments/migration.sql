CREATE TABLE "attachments" (
    "id" UUID NOT NULL,
    "householdId" UUID NOT NULL,
    "transactionId" UUID,
    "debtId" UUID,
    "payload" BYTEA NOT NULL,
    "content" BYTEA NOT NULL,
    "size" INTEGER NOT NULL,
    "keyVersion" INTEGER NOT NULL,
    "createdAt" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "attachments_pkey" PRIMARY KEY ("id"),
    -- De un movimiento o de una deuda, nunca de los dos ni de ninguno
    CONSTRAINT "attachments_one_owner" CHECK (num_nonnulls("transactionId", "debtId") = 1)
);

CREATE INDEX "attachments_householdId_idx" ON "attachments"("householdId");
CREATE INDEX "attachments_transactionId_idx" ON "attachments"("transactionId");
CREATE INDEX "attachments_debtId_idx" ON "attachments"("debtId");

ALTER TABLE "attachments" ADD CONSTRAINT "attachments_householdId_fkey" FOREIGN KEY ("householdId") REFERENCES "households"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "attachments" ADD CONSTRAINT "attachments_transactionId_fkey" FOREIGN KEY ("transactionId") REFERENCES "transactions"("id") ON DELETE CASCADE ON UPDATE CASCADE;
ALTER TABLE "attachments" ADD CONSTRAINT "attachments_debtId_fkey" FOREIGN KEY ("debtId") REFERENCES "debts"("id") ON DELETE CASCADE ON UPDATE CASCADE;

-- El borrado de movimientos y deudas es lógico: sus archivos se borran de verdad,
-- sin depender de que cada camino de borrado se acuerde.
CREATE FUNCTION "delete_owner_attachments"() RETURNS trigger AS $$
BEGIN
  IF TG_TABLE_NAME = 'transactions' THEN
    DELETE FROM "attachments" WHERE "transactionId" = NEW."id";
  ELSE
    DELETE FROM "attachments" WHERE "debtId" = NEW."id";
  END IF;
  RETURN NEW;
END;
$$ LANGUAGE plpgsql;

CREATE TRIGGER "transactions_delete_attachments" AFTER UPDATE OF "deletedAt" ON "transactions"
  FOR EACH ROW WHEN (NEW."deletedAt" IS NOT NULL) EXECUTE FUNCTION "delete_owner_attachments"();
CREATE TRIGGER "debts_delete_attachments" AFTER UPDATE OF "deletedAt" ON "debts"
  FOR EACH ROW WHEN (NEW."deletedAt" IS NOT NULL) EXECUTE FUNCTION "delete_owner_attachments"();
