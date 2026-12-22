CREATE TABLE "learn_content" (
    "id" INTEGER NOT NULL DEFAULT 1,
    "data" JSONB NOT NULL,
    "updatedAt" TIMESTAMPTZ NOT NULL,

    CONSTRAINT "learn_content_pkey" PRIMARY KEY ("id"),
    CONSTRAINT "learn_content_single_row" CHECK ("id" = 1)
);
