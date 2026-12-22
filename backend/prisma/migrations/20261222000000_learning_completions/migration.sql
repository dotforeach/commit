CREATE TABLE "learning_completions" (
    "userId" UUID NOT NULL,
    "slug" TEXT NOT NULL,
    "completedAt" TIMESTAMPTZ NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "learning_completions_pkey" PRIMARY KEY ("userId", "slug")
);

ALTER TABLE "learning_completions" ADD CONSTRAINT "learning_completions_userId_fkey" FOREIGN KEY ("userId") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;
