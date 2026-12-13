# Vertex Docs – Production Database Migration Audit: Render PostgreSQL to Supabase Free

**Project:** JM Vertex Technologies – Vertex Docs Mobile App  
**Canonical Repository:** `C:\Users\aswin\AndroidStudioProjects\Vertex-Docs-Mobile-App-Development`  
**Audit Date:** 2026-12-10  
**Mode:** Strictly Read-Only Audit (Zero production, database, environment, or Git modifications)  

---

## 1. Executive Summary
This audit evaluates migrating the Vertex Docs production database from **Render PostgreSQL** to **Supabase PostgreSQL (Free plan)** while keeping the Node.js/Express backend hosted on **Render** and the Flutter mobile client and S3/local file-storage architecture unchanged.

- **Schema & Engine Compatibility:** **High.** The backend uses `@prisma/client` / `prisma` `^6.4.1` across **36 tables** and **2 PostgreSQL enums** (`ConsentType`, `ConsentStatus`) with **19 Prisma migrations**. It uses **zero** PostgreSQL extensions, **zero** custom triggers/functions/sequences, and **zero** direct `pg` connections outside Prisma.
- **Critical Network Constraint (Verified):** Render's outbound network is **IPv4-only**, whereas Supabase's Direct Connection (`db.<ref>.supabase.co:5432`) is **IPv6-only** on the Free plan. Render **cannot** reach Supabase Direct Connection without a paid Supabase Pro + IPv4 add-on.
- **Required Connection Method:** Render must use Supabase's **IPv4 Shared Session Pooler** (`aws-0-<region>.pooler.supabase.com:5432`), which supports both Prisma's prepared statements and `prisma migrate deploy` advisory locks executed synchronously at startup by `backend/src/startup.ts`.
- **Operational Trade-offs on Supabase Free:** The Free plan enforces a **500 MB database cap**, **5 GB/month standard egress**, **7-day inactivity pause**, and **no automatic backups or Point-in-Time Recovery (PITR)**.

**Final Recommendation:** **CONDITIONAL GO**  
Migration is technically feasible without modifying application code, **provided** the owner confirms current Render DB size (`<< 500 MB`) and monthly egress (`< 5 GB`), sets up automated external `pg_dump` backups, configures Supabase's **IPv4 Session Pooler (`:5432`)** with a bounded `?connection_limit=5`, and validates a full restore in staging before production cutover.

---

## 2. Existing Production Database Architecture (Verified Facts)
- **ORM & CLI:** `@prisma/client: ^6.4.1` and `prisma: ^6.4.1` (both in `backend/package.json` `dependencies`).
- **Datasource (`backend/prisma/schema.prisma`):**
  - `provider = "postgresql"`
  - `url = env("DATABASE_URL")`
  - `shadowDatabaseUrl = env("SHADOW_DATABASE_URL")` (used only by `prisma migrate dev`; not required in production)
  - `directUrl` is **not** configured.
- **Initialization & Pooling (`backend/src/lib/prisma.ts`):** Single `PrismaClient` singleton (`global.__prisma` cached in non-production); no external `pg.Pool` or `pg.Client` drivers exist in `backend/src/`.
- **Raw SQL Usage:** Only parameterized `prisma.$queryRaw` / `prisma.$executeRaw` in `health.routes.ts`, `admin.service.ts`, `admin-ops.service.ts`, `ollama-quota.service.ts`, `sse-ticket.service.ts`, and `test-db-connection.ts`.
- **Startup Migrations (`backend/src/startup.ts`, `backend/src/server.ts`):** `startServer()` synchronously executes `prisma migrate deploy` via `execFileSync` before `app.listen(port, "0.0.0.0")`, failing closed (exit code `1`) on migration error.
- **Environment Variable Names (Values Never Inspected/Printed):**
  - `backend/src/config/environment.ts` requires `DATABASE_URL`.
  - Local `backend/.env` defines `DATABASE_URL`, `SHADOW_DATABASE_URL`, `DIRECT_URL` (presence of keys only; `DIRECT_URL` is unused by `schema.prisma`).
  - `backend/.env.example`, `.env.production.example`, `.env.staging` reference `DATABASE_URL` (and `SHADOW_DATABASE_URL` in `.env.example`).
- **Migration History:** 19 chronological migrations in `backend/prisma/migrations/` from `20261029151928_init` through `20261208162000_add_user_presence`. *(Production `_prisma_migrations` state was not queried during this read-only audit; requires owner verification before cutover.)*

---

## 3. Schema & Table Inventory (36 Models, 2 Enums)

| Category | Tables (`@@map`) | Key FKs & Delete Behavior | Key Constraints / Nullable / PII / Financial Notes |
|---|---|---|---|
| **Identity & Sessions** | `users`, `refresh_tokens`, `password_reset_otps`, `password_reset_tokens`, `user_presences` | `refresh_tokens`, `password_reset_otps`, `password_reset_tokens`, `user_presences` -> `users(id)` `ON DELETE CASCADE` | **PII & Auth:** `users.email` (unique), `password_hash` (nullable for Google OAuth), `google_id` (unique nullable), `role`, `is_active`, `use_custom_permissions`, `custom_permissions[]`, `last_login_at`, `ip_address`. |
| **Financial & Subscriptions** | `payments`, `subscription_transactions`, `subscription_plans` | `payments.user_id` & `subscription_transactions.user_id` -> `users(id)` `ON DELETE SET NULL` | **Financial (CRITICAL):** Razorpay `order_id` (unique), `payment_id` (unique nullable on `payments`), `signature`, `amount` (paise), `status`, `is_anonymized`, `dispute_pending`. Preserves financial audit trail even if user deleted. |
| **Consent & Compliance** | `consent_audit_logs` | `user_id` -> `users(id)` `ON DELETE SET NULL` | **Compliance (CRITICAL):** Uses enums `ConsentType` & `ConsentStatus`; `user_hash` nullable; `users` also stores `terms_accepted_at`, `terms_version`, `privacy_notice_ack_at`, `privacy_policy_version`, `cloud_ai_consent`, `marketing_opt_in`. |
| **Documents & AI** | `documents`, `document_chunks`, `ai_conversations`, `ai_messages`, `ai_jobs` | `documents.user_id` -> `users(id)` `CASCADE`; `ai_conversations.document_id` & `ai_jobs.document_id` -> `documents(id)` `SET NULL`; `document_chunks` -> `documents` & `users` `CASCADE` | **Storage Refs & Heavy Text:** `documents.storage_path`, `storage_key` (unique), `checksum_sha256`, `file_size_bytes` (`BigInt`). `document_chunks.content` / `embedding_json` (`@db.Text`) and `ai_messages.content` are primary DB size growth drivers. |
| **Assistant & Usage** | `assistant_conversations`, `assistant_messages`, `assistant_feedback`, `assistant_daily_usages`, `usage_events` | `assistant_conversations`, `assistant_daily_usages`, `usage_events` -> `users(id)` `CASCADE`; child tables -> `assistant_conversations(id)` `CASCADE` | Unique `[user_id, date]` on `assistant_daily_usages`. |
| **Teams & Workflows** | `teams`, `team_members`, `team_invitations`, `workflows`, `workflow_executions` | `teams.owner_id`, `team_members`, `workflows.user_id`, `workflow_executions` -> `CASCADE`; `team_invitations.invited_id` & `workflows.team_id` -> `SET NULL` | Unique `[team_id, user_id]` on `team_members`; `team_invitations.token_hash` unique. |
| **E-Signatures** | `signatures`, `signature_requests`, `signature_recipients`, `signature_fields`, `signature_audit_logs` | `signatures`, `signature_requests` -> `users(id)` `CASCADE`; recipients/fields/logs -> `signature_requests(id)` `CASCADE` | `signatures.image_data` (`@db.Text` Base64) can grow DB size; `signature_recipients.token_hash` unique; `signature_audit_logs` holds legal IP/email signing trail. |
| **Admin, Support & SSE** | `admin_audit_logs`, `admin_login_history`, `document_operation_logs`, `support_tickets`, `support_ticket_messages`, `announcements`, `admin_sse_tickets` | `admin_audit_logs`, `admin_login_history`, `document_operation_logs`, `support_tickets`, `support_ticket_messages`, `announcements` -> `users(id)` `SET NULL`; `admin_sse_tickets` -> `users(id)` `CASCADE` | **Audit & PII:** `admin_audit_logs`, `admin_login_history` (emails, IPs, user agents), `admin_sse_tickets.ticket_hash` unique. |

---

## 4. Data Preservation Requirements
- **Zero-Loss / No-Anonymization Tables:** `users` (including `password_hash`, `role`, `custom_permissions`, `storage_quota_bytes`, `storage_used_bytes`, `subscription_status`, consent timestamps), `payments`, `subscription_transactions`, `subscription_plans`, `consent_audit_logs`, `documents` (preserving exact `storage_key` and `storage_path` references to S3/local files), `signatures`, `signature_requests` / `signature_recipients` / `signature_fields` / `signature_audit_logs`, `admin_audit_logs`, `admin_login_history`, and `support_tickets` / `support_ticket_messages`.
- **Transient / Reconstructible Data:** `admin_sse_tickets` (short-lived), `password_reset_otps` / `password_reset_tokens` (short-lived), and `user_presences` (refreshes every 45s heartbeat), though full `pg_dump` preserves all 36 tables cleanly.

---

## 5. Supabase Free Compatibility Assessment

| Limit / Behavior | Supabase Free Limit (Official Docs) | Impact on Vertex Docs | Risk Level |
|---|---|---|---|
| **Database Size** | **500 MB** | `document_chunks` (`embedding_json` + extracted text), `signatures.image_data` (Base64), `ai_messages`, and `admin_audit_logs` can consume space as users grow. Must check current Render DB size before cutover. | **HIGH** |
| **Egress** | **5 GB/month** standard (+ 5 GB cached) | Admin SSE (`GET /api/admin/stream` 15s snapshots querying `AdminService` + `PresenceService`), `document_chunks` RAG queries, and `admin_audit_logs` reads contribute to DB egress. | **MEDIUM–HIGH** |
| **File Storage** | **1 GB** | **Unaffected** — existing AWS S3 / Render local filesystem (`STORAGE_DRIVER`) remains unchanged; Supabase Storage is not used. | **LOW** |
| **Inactivity Pause** | **Paused after 7 days** of low/no DB activity | Active users or periodic `/api/health` (`SELECT 1`) prevent pausing; however, if Render Free web service sleeps and zero requests arrive for 7 days, Supabase pauses the DB until manually resumed in Dashboard. | **MEDIUM** |
| **Backups & PITR** | **None included** on Free plan | Zero automated daily backups or Point-in-Time Recovery. Accidental data loss or bad writes cannot be rolled back via Supabase UI. External automated `pg_dump` is **mandatory**. | **CRITICAL** |
| **Network (IPv4 vs IPv6)** | Direct `:5432` is **IPv6-only**; Shared Pooler is **IPv4** | Render outbound is **IPv4-only**. Direct connection will fail with `ENETUNREACH` / `Can't reach database server`. | **BLOCKER if misconfigured** |
| **Connection Limits** | Shared Session Pooler (`:5432`) has limited concurrent client slots (~15–20 on Free micro) | Prisma's default pool per Node process is small (~3–5); safe for 1 Render instance if `?connection_limit=5` is appended. Scaling to many instances would exhaust Session Pooler slots. | **MEDIUM** |

---

## 6. Prisma Connection Strategy
- **Selected Endpoint:** **Supabase Shared Session Pooler (`aws-0-<region>.pooler.supabase.com:5432`)** over IPv4.
- **Why NOT Direct Connection (`db.<ref>.supabase.co:5432`):** IPv6-only on Supabase Free; unreachable from Render's IPv4-only outbound network.
- **Why NOT Transaction Pooler (`:6543`):** While IPv4-compatible, Transaction Mode does not support PostgreSQL session-level advisory locks required by `prisma migrate deploy` in `backend/src/startup.ts` (and `schema.prisma` does not define `directUrl`).
- **Prisma `^6.4.1` Compatibility:** Fully compatible with Supabase Session Pooler (`:5432`) without `?pgbouncer=true` (prepared statements and `prisma migrate deploy` work natively).
- **Recommended `DATABASE_URL` Format (Placeholder Only):**
  `postgresql://postgres.<PROJECT_REF>:<URL_ENCODED_PASSWORD>@aws-0-<REGION>.pooler.supabase.com:5432/postgres?sslmode=require&connection_limit=5`

---

## 7. Backup & Restore Procedure (Render -> Local/Off-Site -> Supabase)

1. **Avoid Exposing Passwords:** Never pass credentials on the CLI or store them in Git. Use `PGPASSWORD` in an isolated local shell session or a `.pgpass` file (`chmod 600`), and store backup files outside the repository.
2. **Take Custom-Format Backup from Render PostgreSQL:**
   ```bash
   pg_dump --format=custom --no-owner --no-acl --verbose \
     --file="vertex_docs_prod_$(date +%Y%m%d_%H%M%S).dump" \
     "<RENDER_EXTERNAL_DATABASE_URL>"
   ```
3. **Verify Backup Archive Integrity:**
   ```bash
   pg_restore --list "vertex_docs_prod_<TIMESTAMP>.dump" | head -n 40
   ```
4. **Dry-Run Restore into a Separate Local/Test PostgreSQL Database:**
   ```bash
   pg_restore --clean --if-exists --no-owner --no-acl \
     --dbname="<TEST_DATABASE_URL>" "vertex_docs_prod_<TIMESTAMP>.dump"
   ```
   Validate row counts across `users`, `documents`, `payments`, `subscription_transactions`, `consent_audit_logs`, `admin_audit_logs`, and `_prisma_migrations`, plus foreign-key integrity.
5. **Independent Off-Site Backup:** Copy the verified `.dump` (encrypted at rest, e.g., GPG/AES-256) to an independent off-site location (private S3 bucket or encrypted offline storage) before cutover and on a recurring schedule thereafter.

---

## 8. Staged Migration Plan
- **A. Create Supabase Project:** Provision in the region closest to the Render backend (e.g., `ap-south-1` / `us-east-1` matching Render) on Free plan.
- **B. Securely Configure Credentials:** Generate a strong DB password (URL-encode special characters) and obtain the **Session Pooler (`:5432`)** URI from Supabase Project Settings -> Database.
- **C. Take & Verify Render Backup:** Run `pg_dump --format=custom` during low-traffic maintenance window; verify with `pg_restore --list`.
- **D. Restore Copy into Supabase:** Restore into Supabase using `pg_restore --no-owner --no-acl --dbname="<SUPABASE_SESSION_POOLER_URL>"` (or `prisma migrate deploy` first on empty Supabase DB followed by data-only restore if preferred; full `pg_dump` including `_prisma_migrations` keeps migration history identical).
- **E. Validate Schema & Data:** Confirm all 19 `_prisma_migrations` rows have `finished_at IS NOT NULL`, verify row counts match Render source, and check total DB size (`SELECT pg_database_size('postgres')`) is safely `< 500 MB`.
- **F. Staging Validation:** Point a staging/local backend instance at Supabase Session Pooler and run full verification (Steps G–K below).
- **G–K. Functional Verification (Staging):**
  - **G:** Registration (`POST /api/auth/register` + `ConsentAuditLog`), login, refresh token rotation, and `POST /api/auth/heartbeat`.
  - **H:** `SUPER_ADMIN` (`MAIN_ADMIN`), `OPERATIONS_ADMIN`/`FINANCE_ADMIN`/`SUPPORT_ADMIN` (`TEAM_ADMIN`), and `USER` RBAC checks + `GET /api/admin/presence` + SSE `/api/admin/stream`.
  - **I:** Payment order lookup, Razorpay webhook signature verification, and subscription status transitions using test/sandbox payloads (no live charges).
  - **J:** `consent_audit_logs` and `admin_audit_logs` / `admin_login_history` continuity.
  - **K:** `documents` metadata & `storage_key` / `storage_path` resolution against existing S3/storage.
- **L. Production Maintenance Window & Final Sync:** Briefly put app in read-only/maintenance mode (or pause writes), take final `pg_dump` from Render, restore into Supabase, and re-verify row counts.
- **M. Update Render Env Vars (After Explicit Approval):** Update `DATABASE_URL` on Render to Supabase Session Pooler URI (`?sslmode=require&connection_limit=5`).
- **N. Deploy & Smoke Test:** Redeploy Render service, confirm `startup.ts` logs `No pending migrations to apply`, verify `/api/health`, `/api/health/ready`, login, and document listing.
- **O. Retain Render PostgreSQL:** Keep the Render PostgreSQL instance intact (read-only / unlinked) for an agreed soak window before retirement.

---

## 9. Testing Checklist
- [ ] `npx prisma migrate status` against restored Supabase DB reports 19/19 migrations applied, 0 pending.
- [ ] Row counts for all 36 tables match Render source 1:1.
- [ ] `GET /api/health`, `/api/health/live`, `/api/health/ready` return `200` (`databaseReady: true`, `migrationsApplied >= 19`).
- [ ] User registration, email/password login, Google OAuth login, token refresh, logout, and heartbeat pass.
- [ ] Flutter mobile app connects to Render URL and loads existing documents, PDF editor, and user profile.
- [ ] Web Admin login, `UsersPage` presence badges, and SSE `/api/admin/stream` snapshots work.
- [ ] Payment & subscription status queries (`payments`, `subscription_transactions`, `subscription_plans`) match pre-migration values.

---

## 10. Rollback Plan & Data Divergence Prevention
- **Immediate Rollback (< 5 minutes):** In Render Dashboard, revert `DATABASE_URL` back to the preserved Render PostgreSQL connection string and trigger a Render restart/redeploy.
- **Preventing Data Divergence:**
  1. Perform cutover during a short maintenance window with writes paused until smoke tests pass.
  2. Do **not** delete or modify Render PostgreSQL during the soak window.
  3. If rollback is triggered **after** live writes occurred on Supabase, export a delta `pg_dump` from Supabase before switching `DATABASE_URL` back to Render so new registrations, payments, or consent logs can be reconciled cleanly without silent data loss.

---

## 11. Risks & Blockers
1. **No Automated Backups / PITR on Supabase Free (CRITICAL):** Must be mitigated with scheduled external `pg_dump` backups.
2. **Unknown Current Render DB Size & Monthly Egress (BLOCKER UNTIL CHECKED):** If Render DB is near/above `500 MB` or monthly DB egress exceeds `5 GB`, Supabase Free will throttle or reject writes.
3. **IPv6 Direct Connection Incompatibility (HIGH if misconfigured):** Using Supabase Direct `:5432` instead of Shared Session Pooler `:5432` will break Render connectivity.
4. **7-Day Inactivity Pause (MEDIUM):** Free tier pauses after 7 days of inactivity; active production traffic or external health pings prevent this, but Render Free sleep + zero users for 7 days would trigger a pause.

---

## 12. Required Owner Decisions
1. Confirm current Render PostgreSQL database size (`< 500 MB`?) and estimated monthly DB egress (`< 5 GB`?).
2. Confirm willingness to run on a plan without built-in backups/PITR (and where automated external `pg_dump` backups will be stored), or upgrade to Supabase Pro (`$25/mo`) if PITR/daily backups are required for financial/Razorpay compliance.
3. Confirm target Supabase AWS region matching the Render backend region.
4. Approve the maintenance window duration and Render PostgreSQL retention period post-cutover.

---

## 13. Final Recommendation
**CONDITIONAL GO** — The Vertex Docs Prisma schema (`^6.4.1`, 36 tables, 19 migrations, 0 extensions/triggers) is cleanly compatible with Supabase PostgreSQL via the **IPv4 Shared Session Pooler (`:5432`)**, and no application code changes are required. Proceed to staging restore and testing only after the owner confirms current DB size/egress fit within Supabase Free limits and establishes an external backup schedule.
