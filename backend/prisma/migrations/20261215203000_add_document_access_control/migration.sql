-- Add document-level access control fields on documents
ALTER TABLE "documents"
  ADD COLUMN IF NOT EXISTS "general_access" TEXT NOT NULL DEFAULT 'RESTRICTED',
  ADD COLUMN IF NOT EXISTS "link_permission" TEXT NOT NULL DEFAULT 'VIEWER',
  ADD COLUMN IF NOT EXISTS "share_token" TEXT;

CREATE UNIQUE INDEX IF NOT EXISTS "documents_share_token_key" ON "documents"("share_token");

-- Create document_permissions table
CREATE TABLE IF NOT EXISTS "document_permissions" (
  "id" TEXT NOT NULL,
  "document_id" TEXT NOT NULL,
  "owner_id" TEXT NOT NULL,
  "user_id" TEXT,
  "invited_email" TEXT NOT NULL,
  "permission_role" TEXT NOT NULL DEFAULT 'VIEWER',
  "access_status" TEXT NOT NULL DEFAULT 'ACTIVE',
  "created_at" TIMESTAMP(3) NOT NULL DEFAULT CURRENT_TIMESTAMP,
  "updated_at" TIMESTAMP(3) NOT NULL,

  CONSTRAINT "document_permissions_pkey" PRIMARY KEY ("id")
);

CREATE UNIQUE INDEX IF NOT EXISTS "document_permissions_document_id_invited_email_key"
  ON "document_permissions"("document_id", "invited_email");
CREATE INDEX IF NOT EXISTS "document_permissions_document_id_idx"
  ON "document_permissions"("document_id");
CREATE INDEX IF NOT EXISTS "document_permissions_user_id_idx"
  ON "document_permissions"("user_id");
CREATE INDEX IF NOT EXISTS "document_permissions_owner_id_idx"
  ON "document_permissions"("owner_id");

ALTER TABLE "document_permissions"
  ADD CONSTRAINT "document_permissions_document_id_fkey"
  FOREIGN KEY ("document_id") REFERENCES "documents"("id") ON DELETE CASCADE ON UPDATE CASCADE;

ALTER TABLE "document_permissions"
  ADD CONSTRAINT "document_permissions_owner_id_fkey"
  FOREIGN KEY ("owner_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;

ALTER TABLE "document_permissions"
  ADD CONSTRAINT "document_permissions_user_id_fkey"
  FOREIGN KEY ("user_id") REFERENCES "users"("id") ON DELETE CASCADE ON UPDATE CASCADE;
