-- Mensajes privados con la clave de la conversación (X-Wing): DIRECT admite keyVersion 1.
-- (null = crypto_box clásico).
ALTER TABLE "messages" DROP CONSTRAINT "messages_kind_shape";
ALTER TABLE "messages" ADD CONSTRAINT "messages_kind_shape" CHECK (
  ("kind" = 'DIRECT' AND "recipientId" IS NOT NULL AND ("keyVersion" IS NULL OR "keyVersion" = 1)) OR
  ("kind" = 'HOUSEHOLD' AND "recipientId" IS NULL AND "keyVersion" IS NOT NULL)
);
