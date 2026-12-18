-- AlterTable
ALTER TABLE "users"
ADD COLUMN IF NOT EXISTS "email_verified" BOOLEAN NOT NULL DEFAULT false,
ADD COLUMN IF NOT EXISTS "email_verified_at" TIMESTAMP(3);

-- CreateTable
CREATE TABLE IF NOT EXISTS "email_verification_otps" (
    "id" TEXT NOT NULL,
    "normalized_email" TEXT NOT NULL,
    "purpose" TEXT NOT NULL DEFAULT 'REGISTRATION',
    "code_hash" TEXT NOT NULL,
    "attempts" INTEGER NOT NULL DEFAULT 0,
    "max_attempts" INTEGER NOT NULL DEFAULT 5,
    "expires_at" TIMESTAMP(3) NOT NULL,
    "cooldown_until" TIMESTAMP(3) NOT NULL,
    "verified_at" TIMESTAMP(3),
    "consumed_at" TIMESTAMP(3),
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "email_verification_otps_pkey" PRIMARY KEY ("id")
);

-- CreateTable
CREATE TABLE IF NOT EXISTS "email_verification_tickets" (
    "id" TEXT NOT NULL,
    "normalized_email" TEXT NOT NULL,
    "purpose" TEXT NOT NULL DEFAULT 'REGISTRATION',
    "ticket_hash" TEXT NOT NULL,
    "expires_at" TIMESTAMP(3) NOT NULL,
    "used" BOOLEAN NOT NULL DEFAULT false,
    "used_at" TIMESTAMP(3),
    "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

    CONSTRAINT "email_verification_tickets_pkey" PRIMARY KEY ("id")
);

-- CreateIndex
CREATE INDEX IF NOT EXISTS "email_verification_otps_normalized_email_purpose_consumed_a_idx"
ON "email_verification_otps"("normalized_email", "purpose", "consumed_at", "created_at");

-- CreateIndex
CREATE INDEX IF NOT EXISTS "email_verification_otps_expires_at_idx"
ON "email_verification_otps"("expires_at");

-- CreateIndex
CREATE UNIQUE INDEX IF NOT EXISTS "email_verification_tickets_ticket_hash_key"
ON "email_verification_tickets"("ticket_hash");

-- CreateIndex
CREATE INDEX IF NOT EXISTS "email_verification_tickets_normalized_email_purpose_used_idx"
ON "email_verification_tickets"("normalized_email", "purpose", "used");

-- CreateIndex
CREATE INDEX IF NOT EXISTS "email_verification_tickets_expires_at_idx"
ON "email_verification_tickets"("expires_at");
