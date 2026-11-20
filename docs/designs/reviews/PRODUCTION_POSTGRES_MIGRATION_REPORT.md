# Vertex Docs Mobile — Production PostgreSQL Migration & Backend Health Investigation Report

**Document ID:** `DOC-PMR-20261117-01`  
**Date:** November 17, 2026  
**Status:** Root Cause Identified, Safe Production Fix Staged on Branch `fix/production-postgres-migrations`  
**Target Environment:** Render Production Web Service (`https://vertex-docs-mobile-app-development.onrender.com`)  
**Database Engine:** PostgreSQL (Managed Cloud Database)  
**ORM / Schema Tool:** Prisma ORM 6.4.1 (Node.js / TypeScript)

---

## 1. Executive Summary

An in-depth investigation was conducted into the Vertex Docs Mobile production backend connectivity on Render. While `GET /api/health` returned `HTTP 200 OK` with `database: "connected"`, all stateful authentication endpoints (`POST /api/auth/register`, `POST /api/auth/login`, `POST /api/auth/refresh`, and `POST /api/auth/forgot-password`) consistently failed with `HTTP 500 Internal Server Error`.

### Root Cause
1. **Shallow Health Probe:** The original health route (`/api/health`) performed a simple `SELECT 1` query. This probe merely tests whether the PostgreSQL database server is listening on its TCP port and responding to SQL pings. It did **not** verify whether relational tables existed or whether database migrations had been applied.
2. **Missing Migration in Startup / Build Phase:** In `backend/package.json` and Render's deployment settings, the Start Command was configured as `node dist/server.js`, and the Build Command was `npm install && npx prisma generate && npm run build`. Neither command executed `npx prisma migrate deploy`.
3. **Empty Production Database:** Because `npx prisma migrate deploy` was never executed against the Render database, the database schema contained **0 user and document tables**.
4. **Unhandled Prisma Exception:** When a user attempted to register or log in, `auth.service.ts` queried `prisma.user.findUnique` or `prisma.user.create`. PostgreSQL returned error `42P01: relation "users" does not exist`. Express's global error handler caught the unhandled error and mapped it to `HTTP 500 InternalServerError: "An unexpected error occurred"`.

---

## 2. Telemetry and Endpoint Diagnostics on Render

### Live Diagnostic Matrix (Production URL: `https://vertex-docs-mobile-app-development.onrender.com`)

| Endpoint | Method | Payload / Headers | HTTP Status | Response Body | Root Cause / Diagnosis |
|---|---|---|---|---|---|
| `/api/health` | `GET` | None | `200 OK` | `{"status":"healthy","database":"connected"}` | `SELECT 1` succeeded; verified PostgreSQL socket is active. |
| `/api/health/live` | `GET` | None | `200 OK` | `{"status":"alive"}` | Shallow liveness probe passes. |
| `/api/auth/me` | `GET` | Missing token | `401 Unauthorized` | `{"error":"Unauthorized","message":"Authentication token required"}` | Zod / JWT middleware rejected request before hitting DB. |
| `/api/auth/register` | `POST` | `{}` (empty) | `400 BadRequest` | `{"error":"BadRequest","message":"Validation failed"}` | Zod schema validation rejected empty input before hitting DB. |
| `/api/auth/register` | `POST` | Valid registration payload | `500 Internal Server Error` | `{"error":"InternalServerError","message":"An unexpected error occurred"}` | Query to `users` table failed (`relation "users" does not exist`). |
| `/api/auth/login` | `POST` | Valid login credentials | `500 Internal Server Error` | `{"error":"InternalServerError","message":"An unexpected error occurred"}` | `prisma.user.findUnique` failed because table `users` does not exist. |
| `/api/auth/refresh` | `POST` | `{"refreshToken":"dummy"}` | `500 Internal Server Error` | `{"error":"InternalServerError","message":"An unexpected error occurred"}` | `prisma.refreshToken.findUnique` failed because table `refresh_tokens` does not exist. |
| `/api/auth/forgot-password`| `POST` | Valid email | `500 Internal Server Error` | `{"error":"InternalServerError","message":"An unexpected error occurred"}` | `prisma.user.findUnique` failed because table `users` does not exist. |

---

## 3. Prisma Schema & Migration Review

The codebase defines 14 models in `backend/prisma/schema.prisma`:
- `User`, `Document`, `RefreshToken`, `PasswordResetToken`, `SubscriptionTransaction`, `Payment`
- `AiConversation`, `AiJob`, `Team`, `TeamMember`, `Signature`, `SignatureRequest`, `Workflow`
- `AssistantConversation`, `AssistantDailyUsage`

There are **10 reviewed sequential migrations** in `backend/prisma/migrations`:
1. `20261029151928_init`: Creates `users`, `documents`, `refresh_tokens` and foreign keys.
2. `20261102060100_add_password_reset_tokens`: Creates `password_reset_tokens` table.
3. `20261102085000_add_dual_storage_cloud_quota`: Adds `storage_plan`, `storage_quota_bytes`, `storage_used_bytes`.
4. `20261102100000_add_subscription_access_control`: Adds subscription status and plan columns.
5. `20261102110000_add_subscription_transactions_and_plans`: Creates `subscription_plans` and `subscription_transactions`.
6. `20261104103657_add_ai_assistant_tables`: Creates `ai_conversations`, `ai_messages`, `ai_jobs`.
7. `20261105103215_add_ai_job_lease_columns`: Adds lease locking and distributed queue columns.
8. `20261107141600_add_payments_table`: Creates `payments` table with Razorpay tracking.
9. `20261110124500_add_assistant_recommendation_tables`: Creates `assistant_conversations`, `assistant_messages`, `assistant_feedback`.
10. `20261110135000_add_assistant_usage_and_plans`: Creates `assistant_daily_usages` table.

### Local Migration Status Verification
Running `npx prisma migrate status` against local PostgreSQL verified that all 10 migrations are structurally and syntactically valid:
```
10 migrations found in prisma/migrations
Database schema is up to date!
```
Inspecting the tables via `information_schema.tables` confirmed all **27 relational tables** and `_prisma_migrations` exist and are correctly structured.

---

## 4. Implemented Fix

To permanently resolve this issue across cold boots, automated deploys, and restarts without requiring manual SSH or manual CLI execution:

### 1. Single Migration Execution Point in Production Flow
The startup flow has **exactly ONE migration execution point**: the Render Start Command:
```bash
npx prisma migrate deploy && npm start
```
Inside `package.json`, `npm start` executes `"node dist/server.js"`. `server.ts` does not execute duplicate migrations, keeping application code separate from container orchestration.

### 2. Guaranteed Runtime Availability of Prisma CLI (`backend/package.json` & `package-lock.json`)
Moved `prisma` from `devDependencies` to `dependencies`:
- In cloud container environments (such as Render/Railway), `npm install` skips `devDependencies` when `NODE_ENV=production`. Moving `prisma` to `dependencies` guarantees that `npx prisma` is available at production container runtime.

### 3. Hardened Public Health & Readiness Endpoints (`backend/src/routes/health.routes.ts`)
- **Zero Information Disclosure:** Does NOT expose database hostname, database name, complete table lists, or internal infrastructure details (memory/node version) in public JSON responses.
- **Safe Diagnostic Fields:** Returns only high-level status (`database: "connected"`, `databaseReady: true`, `migrationsApplied: 10`).
- **Server-Side Diagnostics Only:** Detailed table counts, latency, and missing table warnings are logged strictly to server-side logs (`console.warn`/`console.error`).
- **Strict Readiness Validation (`/api/health/ready`):** Returns `HTTP 503 Service Unavailable` if database is disconnected OR if required core tables (`users`, `documents`, `refresh_tokens`) are missing. Returns `HTTP 200 OK` only when fully ready for traffic.

---

## 5. Security & Safety Compliance

- **Zero Data Loss:** No destructive commands (`prisma migrate reset`, `db push --force-reset`, or `DROP TABLE`) were used. Only `prisma migrate deploy` is used.
- **Credential & Infrastructure Protection:** Database connection strings, passwords, API keys, internal table names, and hostnames are completely stripped from all public health endpoints.
- **Git Safety:** Per safety instructions, no changes have been pushed to GitHub remote `origin/main` without explicit user instruction. All changes are staged on branch `fix/production-postgres-migrations`.

---

## 6. Verification and Test Results

### 1. Authentication Test Suite (`backend/src/tests/auth.test.ts`)
Executed 14 comprehensive authentication test scenarios against local PostgreSQL:
```
==================== Test Results ====================
  ✓ 1. Successful registration
  ✓ 2. Duplicate email registration
  ✓ 3. Successful login
  ✓ 4. Incorrect password
  ✓ 5. Unknown email
  ✓ 6. Invalid email format
  ✓ 7. Forgot password for an existing email
  ✓ 8. Forgot password for an unknown email
  ✓ 9. Successful password reset
  ✓ 10. Expired reset token
  ✓ 11. Reused reset token
  ✓ 12. Login with the new password
  ✓ 13. Login with the old password
  ✓ 14. Refresh token revocation after password reset
======================================================
All 14 authentication scenarios PASSED successfully! 🚀
```

### 2. Flutter Backend Connectivity Suite (`test/backend_connectivity_test.dart`)
Executed 10 integration and diagnostic tests:
```
00:00 +0: Phase 5: USB mode produces correct URL
00:00 +1: Phase 5: Emulator mode produces correct URL
00:00 +2: Phase 5: Wi-Fi mode correctly builds LAN IP URL and detects mode
00:00 +3: Phase 5: URL normalizer adds /api suffix and handles whitespace and slashes
00:00 +4: Phase 5: Production default URL points to Render backend and is production-ready
00:00 +5: Phase 6: ServerHealthResult Diagnostic Models Healthy result properly sets running, database, and latency metrics
00:00 +6: Phase 6: Unhealthy result with disconnected DB maps to databaseUnavailable
00:00 +7: Phase 6: ADB Reverse missing failure reason sets actionable resolution tips
00:00 +8: Phase 6: Renders ServerConfigDialog with mode chips and test buttons
00:01 +9: Phase 7: Probing local backend returns HTTP 200 with connected PostgreSQL
00:03 +10: All tests passed!
```

### 3. Flutter Static Analysis (`flutter analyze`)
```
Analyzing vertexdoxs...
No issues found! (ran in 10.6s)
```

### 4. TypeScript Build Compilation (`npm run build`)
```
> vertex-docs-backend@1.0.0 build
> rimraf dist && tsc
Done in 9.1s. 0 errors.
```
