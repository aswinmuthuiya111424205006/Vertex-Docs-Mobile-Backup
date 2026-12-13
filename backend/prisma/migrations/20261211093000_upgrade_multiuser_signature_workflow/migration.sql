-- Additive migration for Multi-User Signature Request & Signing Workflow
-- Adds guest signing & OTP controls, phone number, consent tracking,
-- encrypted/hashed token support, SHA-256 document version integrity,
-- tamper-evident audit hash chaining, signature_events, and user_notifications.

ALTER TABLE "signature_requests"
  ADD COLUMN IF NOT EXISTS "allow_guest_signing" BOOLEAN NOT NULL DEFAULT true,
  ADD COLUMN IF NOT EXISTS "require_otp_verification" BOOLEAN NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS "original_sha256" TEXT,
  ADD COLUMN IF NOT EXISTS "signed_sha256" TEXT,
  ADD COLUMN IF NOT EXISTS "document_version" INTEGER NOT NULL DEFAULT 1,
  ADD COLUMN IF NOT EXISTS "completed_document_id" TEXT;

ALTER TABLE "signature_recipients"
  ADD COLUMN IF NOT EXISTS "phone_number" TEXT,
  ADD COLUMN IF NOT EXISTS "encrypted_signing_token" TEXT,
  ADD COLUMN IF NOT EXISTS "otp_code_hash" TEXT,
  ADD COLUMN IF NOT EXISTS "otp_expires_at" TIMESTAMP(3),
  ADD COLUMN IF NOT EXISTS "otp_verified_at" TIMESTAMP(3),
  ADD COLUMN IF NOT EXISTS "consent_accepted_at" TIMESTAMP(3),
  ADD COLUMN IF NOT EXISTS "consent_ip" TEXT,
  ADD COLUMN IF NOT EXISTS "consent_text" TEXT;

ALTER TABLE "signature_audit_logs"
  ADD COLUMN IF NOT EXISTS "previous_hash" TEXT,
  ADD COLUMN IF NOT EXISTS "entry_hash" TEXT,
  ADD COLUMN IF NOT EXISTS "document_hash" TEXT;

CREATE TABLE IF NOT EXISTS "signature_events" (
  "id" TEXT NOT NULL,
  "request_id" TEXT NOT NULL,
  "recipient_id" TEXT,
  "actor_user_id" TEXT,
  "event_type" TEXT NOT NULL,
  "actor_email" TEXT NOT NULL,
  "actor_name" TEXT,
  "message" TEXT,
  "metadata" JSONB,
  "ip_address" TEXT,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

  CONSTRAINT "signature_events_pkey" PRIMARY KEY ("id")
);

CREATE INDEX IF NOT EXISTS "signature_events_request_id_idx" ON "signature_events"("request_id");
CREATE INDEX IF NOT EXISTS "signature_events_recipient_id_idx" ON "signature_events"("recipient_id");
CREATE INDEX IF NOT EXISTS "signature_events_event_type_idx" ON "signature_events"("event_type");
CREATE INDEX IF NOT EXISTS "signature_events_created_at_idx" ON "signature_events"("created_at");

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'signature_events_request_id_fkey'
  ) THEN
    ALTER TABLE "signature_events"
      ADD CONSTRAINT "signature_events_request_id_fkey"
      FOREIGN KEY ("request_id") REFERENCES "signature_requests"("id")
      ON DELETE CASCADE ON UPDATE CASCADE;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'signature_events_recipient_id_fkey'
  ) THEN
    ALTER TABLE "signature_events"
      ADD CONSTRAINT "signature_events_recipient_id_fkey"
      FOREIGN KEY ("recipient_id") REFERENCES "signature_recipients"("id")
      ON DELETE SET NULL ON UPDATE CASCADE;
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'signature_events_actor_user_id_fkey'
  ) THEN
    ALTER TABLE "signature_events"
      ADD CONSTRAINT "signature_events_actor_user_id_fkey"
      FOREIGN KEY ("actor_user_id") REFERENCES "users"("id")
      ON DELETE SET NULL ON UPDATE CASCADE;
  END IF;
END $$;

CREATE TABLE IF NOT EXISTS "user_notifications" (
  "id" TEXT NOT NULL,
  "user_id" TEXT,
  "recipient_email" TEXT,
  "type" TEXT NOT NULL,
  "title" TEXT NOT NULL,
  "body" TEXT NOT NULL,
  "request_id" TEXT,
  "is_read" BOOLEAN NOT NULL DEFAULT false,
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,

  CONSTRAINT "user_notifications_pkey" PRIMARY KEY ("id")
);

CREATE INDEX IF NOT EXISTS "user_notifications_user_id_idx" ON "user_notifications"("user_id");
CREATE INDEX IF NOT EXISTS "user_notifications_recipient_email_idx" ON "user_notifications"("recipient_email");
CREATE INDEX IF NOT EXISTS "user_notifications_is_read_idx" ON "user_notifications"("is_read");
CREATE INDEX IF NOT EXISTS "user_notifications_created_at_idx" ON "user_notifications"("created_at");

DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_constraint WHERE conname = 'user_notifications_user_id_fkey'
  ) THEN
    ALTER TABLE "user_notifications"
      ADD CONSTRAINT "user_notifications_user_id_fkey"
      FOREIGN KEY ("user_id") REFERENCES "users"("id")
      ON DELETE CASCADE ON UPDATE CASCADE;
  END IF;
END $$;
