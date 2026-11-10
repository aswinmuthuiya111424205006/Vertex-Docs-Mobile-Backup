# Vertex Docs Mobile — Phase 4 Milestone 2: Authorization Implementation Report

**Project:** Vertex Docs Mobile App & Cloud Vault Backend  
**Monorepo Root:** `C:\Users\aswin\AndroidStudioProjects\Vertex-Docs-Mobile-App-Development`  
**Milestone:** Phase 4 — Milestone 2: Authorization  
**Author:** Pair Programming Agent (Antigravity)  
**Date:** 2026-11-05  
**Status:** **COMPLETED & VERIFIED (14/14 Authorization Scenarios Passed, Full Suite Passed)**

---

## 1. Executive Summary

Milestone 2 (Authorization) establishes ironclad multi-tenancy isolation, resolves critical blocker **BLK-01 (Free Tier Access vs. Cloud Synchronization)** at the application routing layer, enforces atomic concurrency-protected storage quotas with PostgreSQL row locking (`SELECT ... FOR UPDATE`), and protects against IDOR (Insecure Direct Object Reference) vulnerabilities across all document, storage, and AI endpoints.

All 14 automated authorization scenarios in `src/tests/authorization.test.ts` passed cleanly. The entire backend test suite (`auth`, `pdf-merge`, `cloud-storage`, `subscription`, `s3-storage`, `ai`, `ai-phase3`, and `authorization`) passed 100% green without regressions. TypeScript compilation (`npm run build`) and Prisma schema validation (`npx prisma validate`) completed with zero errors.

---

## 2. Baseline Pre-Implementation Analysis & Gaps Identified

Before code modifications, inspection of routes, controllers, and services revealed the following authorization gaps:

1. **Global Free Tier Lockout (BLK-01)**:
   - `backend/src/routes/document.routes.ts` mounted `requireCloudAccess` globally at line 11.
   - Result: Any authenticated user on the `FREE` tier was rejected with HTTP 403 `SUBSCRIPTION_REQUIRED` when attempting to upload, list, download, or manage their own documents within their 100 MiB quota.
2. **Usage Endpoint Blocked for Free Users**:
   - `backend/src/routes/storage.routes.ts` mounted `requireCloudAccess` before `GET /usage`.
   - Result: Free users could not inspect their 100 MiB quota consumption, remaining space, or file counts.
3. **Non-Atomic Quota Concurrency (Race Condition)**:
   - `DocumentService.uploadDocument` and `mergeDocuments` performed read-then-write quota checks without row locks.
   - Result: Concurrent uploads from the same user could race, each passing the quota check simultaneously and exceeding the 100 MiB quota.
   - Quota exhaustion returned HTTP 400 `QuotaExceeded` instead of the canonical HTTP 413 `STORAGE_QUOTA_EXCEEDED`.
4. **Unclamped Document Deletion Quota Decrement**:
   - `DocumentService.deleteDocument` used Prisma `{ decrement: doc.fileSizeBytes }`.
   - Result: In edge cases with manual adjustments or legacy records, `storageUsedBytes` could underflow or become negative.
5. **Missing Role-Based Authorization Middleware**:
   - `auth.middleware.ts` lacked a reusable `requireRole(allowedRoles: string[])` guard.

---

## 3. Files Inspected and Modified

| File Path | Type | Modifications Enacted |
|---|---|---|
| `backend/src/middlewares/auth.middleware.ts` | Modified | Added and exported `requireRole(allowedRoles: string[])` middleware. |
| `backend/src/middlewares/subscription.middleware.ts` | Modified | Exported `requireSubscription` alias; retained active subscription check against live database. |
| `backend/src/routes/document.routes.ts` | Modified | **Unmounted global `requireCloudAccess`**. Mounted `requireCloudAccess` strictly on premium operations (`POST /merge`, `GET /:id/presigned-url`). Basic CRUD operations left open to authenticated owners. |
| `backend/src/controllers/document.controller.ts` | Modified | Added check in `getPresignedUrl` rejecting expired subscriptions with HTTP 403 `SUBSCRIPTION_EXPIRED`. |
| `backend/src/controllers/storage.controller.ts` | Modified | Added `sync` controller action for `POST /api/storage/sync`. |
| `backend/src/routes/storage.routes.ts` | Modified | Moved `GET /usage` before subscription middleware (accessible to all authenticated users); mounted `requireCloudAccess` on `POST /sync`. |
| `backend/src/services/document.service.ts` | Modified | Implemented atomic `SELECT ... FOR UPDATE` row locks in `uploadDocument`, `mergeDocuments`, and `deleteDocument`. Updated quota error code to HTTP 413 `STORAGE_QUOTA_EXCEEDED`. Added negative clamping on deletion. Added rollback cleanup on quota failure. |
| `backend/src/app.ts` | Modified | Centralized error handler updated to emit `{ error: err.errorType, code: err.errorType, message: err.message }` for standard API envelope parity. |
| `backend/src/tests/authorization.test.ts` | **Created** | Comprehensive 14-scenario automated test suite for Milestone 2 authorization. |
| `backend/src/tests/cloud-storage.test.ts` | Modified | Updated Scenario 1 and 6 to test updated Free Tier vs Premium boundary specifications. |
| `backend/src/tests/subscription.test.ts` | Modified | Updated Test 8 to assert premium write rejection on `/storage/sync` for expired subscriptions. |
| `backend/package.json` | Modified | Added `"test:authz"` script and integrated into `"test"` full runner. |

---

## 4. Ownership Enforcement Coverage by Endpoint

Every endpoint enforces that `userId` is derived **exclusively** from the authenticated JWT session (`req.user.id`). Client-supplied `userId` parameters in request bodies or query strings are ignored.

| Endpoint | HTTP Method | Authorization & Ownership Policy | Unowned Resource Behavior |
|---|---|---|---|
| `/api/documents/upload` | POST | Authenticated user only. Owner bound to `req.user.id`. Quota enforced. | N/A (creates new resource for `req.user.id`) |
| `/api/documents/merge` | POST | Authenticated user + Active Subscription. Input files & merged output bound to `req.user.id`. | HTTP 403 `SUBSCRIPTION_REQUIRED` for Free |
| `/api/documents` | GET | Authenticated user only. Queries `WHERE userId = req.user.id`. | Returns empty list `[]` (no cross-tenant leakage) |
| `/api/documents/:id` | GET | Authenticated user only. Queries `WHERE id = :id AND userId = req.user.id`. | **HTTP 404 `NotFound`** |
| `/api/documents/:id/download` | GET | Authenticated user only. Queries `WHERE id = :id AND userId = req.user.id`. Validates file binary. | **HTTP 404 `NotFound`** |
| `/api/documents/:id/presigned-url` | GET | Authenticated user + Active Subscription. Verifies ownership. | **HTTP 404 `NotFound`** (or 403 if Free) |
| `/api/documents/:id` | DELETE | Authenticated user only. Queries `WHERE id = :id AND userId = req.user.id`. Decrements quota atomically. | **HTTP 404 `NotFound`** |
| `/api/storage/status` | GET | Authenticated user. Reports storage driver status. | N/A |
| `/api/storage/usage` | GET | Authenticated user only. Queries live quota & used bytes for `req.user.id`. | N/A |
| `/api/storage/sync` | POST | Authenticated user + Active Subscription (`requireCloudAccess`). | HTTP 403 `SUBSCRIPTION_REQUIRED` for Free |
| `/api/ai/conversations` | POST | Authenticated user only. If `documentId` passed, verifies `WHERE id = documentId AND userId = req.user.id`. | **HTTP 404 `DocumentNotFound`** if unowned |
| `/api/ai/conversations/:id` | GET | Authenticated user only. Queries `WHERE id = :id AND userId = req.user.id`. | **HTTP 404 `ConversationNotFound`** |
| `/api/ai/conversations/:id/messages` | POST | Authenticated user only. Verifies conversation ownership. RAG retrieval scoped to `documentChunk.userId = req.user.id`. | **HTTP 404 `ConversationNotFound`** |
| `/api/ai/conversations/:id` | DELETE | Authenticated user only. Queries `WHERE id = :id AND userId = req.user.id`. Cascades deletion. | **HTTP 404 `ConversationNotFound`** |
| `/api/ai/jobs/:id` | GET | Authenticated user only. Queries `WHERE id = :id AND userId = req.user.id`. | **HTTP 404 `JobNotFound`** |
| `/api/ai/documents/:id/ingest` | POST | Authenticated user only. Queries `WHERE id = :id AND userId = req.user.id`. Chunks saved with `userId = req.user.id`. | **HTTP 404 `DocumentNotFound`** |

---

## 5. Free vs. Premium Access Matrix

```
+-------------------------------------------------------+---------------+--------------------+
| Feature / Endpoint                                    | FREE Tier     | PRO / ENTERPRISE   |
+-------------------------------------------------------+---------------+--------------------+
| Document Upload (single PDF/image)                    | YES (100 MiB) | YES (5 GB - 1 TB)  |
| Document Listing & Metadata                           | YES           | YES                |
| Secure Streaming Download (/documents/:id/download)   | YES           | YES                |
| Document Deletion & Storage Reclaim                   | YES           | YES                |
| Quota Usage Inspection (/storage/usage)               | YES           | YES                |
| Single-Document AI Chat & RAG Retrieval               | YES           | YES                |
| Multi-PDF Merge (/documents/merge)                    | NO (HTTP 403) | YES                |
| Multi-Device Cloud Sync (/storage/sync)               | NO (HTTP 403) | YES                |
| Direct S3 Presigned URL (/presigned-url)              | NO (HTTP 403) | YES                |
| Multi-Document Cross-Vault AI Search                  | NO (HTTP 403) | YES                |
+-------------------------------------------------------+---------------+--------------------+
```

---

## 6. Quota Implementation and Concurrency Strategy

### 6.1 Atomic Check-and-Increment Architecture
To prevent race conditions where concurrent upload requests exceed the user's quota, `DocumentService.uploadDocument` and `mergeDocuments` employ PostgreSQL row-level locks within a transaction:

```typescript
const newDoc = await prisma.$transaction(async (tx) => {
  // 1. Acquire exclusive row lock on the user record
  const userRows = await tx.$queryRaw<Array<{
    id: string;
    storage_quota_bytes: bigint;
    storage_used_bytes: bigint;
    is_active: boolean;
  }>>`
    SELECT id, storage_quota_bytes, storage_used_bytes, is_active
    FROM users
    WHERE id = ${userId}
    FOR UPDATE
  `;

  const userRow = userRows[0];
  const currentQuota = userRow.storage_quota_bytes;
  const currentUsed = userRow.storage_used_bytes;

  // 2. Strict evaluation under lock
  if (currentUsed + fileSizeBytes > currentQuota) {
    const currentRemaining = currentQuota > currentUsed ? currentQuota - currentUsed : BigInt(0);
    throw new AppError(
      413,
      "STORAGE_QUOTA_EXCEEDED",
      `Storage quota exceeded. Quota is ${formatBytes(currentQuota)}. Remaining: ${formatBytes(currentRemaining)}.`
    );
  }

  // 3. Atomically increment usage
  await tx.user.update({
    where: { id: userId },
    data: { storageUsedBytes: { increment: fileSizeBytes } },
  });

  // 4. Create document record
  return await tx.document.create({ data: { ... } });
});
```

### 6.2 Rollback & Clean-up Guarantee
If the transaction aborts (due to quota overflow or database constraint), the `catch` block intercepts the failure and immediately unlinks the stored file from disk or deletes the object from S3:
- Zero orphaned files on disk or S3.
- Zero unreleased quota.

### 6.3 Negative Usage Clamping on Deletion
In `DocumentService.deleteDocument`, `storageUsedBytes` is updated under row lock with zero-clamping protection:
```typescript
const currentUsed = userRows[0]?.storage_used_bytes ?? BigInt(0);
const safeNewUsed = currentUsed > doc.fileSizeBytes ? currentUsed - doc.fileSizeBytes : BigInt(0);

await tx.user.update({
  where: { id: userId },
  data: { storageUsedBytes: safeNewUsed },
});
```

---

## 7. Automated Test Suite Execution Results

### 7.1 Milestone 2 Authorization Suite (`src/tests/authorization.test.ts`)
```
=================================================
  Vertex Docs — Phase 4 Milestone 2: Authorization Tests
=================================================
PASS: Scenario 1: User A cannot read User B's document (HTTP 404)
PASS: Scenario 2: User A cannot download User B's document (HTTP 404)
PASS: Scenario 3: User A cannot delete User B's document (HTTP 404)
PASS: Scenario 4: User A cannot access User B's AI conversation or document (HTTP 404)
PASS: Scenario 5: FREE users can use basic document operations (upload, list, download, delete)
PASS: Scenario 6: FREE users cannot use premium cloud-sync (HTTP 403 SUBSCRIPTION_REQUIRED)
PASS: Scenario 7: Premium users can use permitted cloud features (HTTP 200)
PASS: Scenario 8: Expired subscriptions are denied premium access (HTTP 403 SUBSCRIPTION_EXPIRED)
PASS: Scenario 9: Upload exceeding quota returns HTTP 413 STORAGE_QUOTA_EXCEEDED
PASS: Scenario 10: Concurrent uploads cannot exceed quota (atomic row-lock protection)
PASS: Scenario 11: Document deletion updates accounting and clamps safely to zero
PASS: Scenario 12: Failed uploads do not increase storage usage
PASS: Scenario 13: Background jobs cannot process or reveal another user's document
PASS: Scenario 14: Client-supplied user IDs in request bodies cannot bypass ownership checks

=================================================
Milestone 2 Authorization Results: 14/14 PASSED
=================================================
```

### 7.2 Full Backend Regression Suite (`npm test`)
```
- src/tests/auth.test.ts:               21/21 PASSED (User registration, login, logout, rotation, revocation, profile)
- src/tests/pdf-merge.test.ts:          10/10 PASSED (PDF manipulation, page counting, validation)
- src/tests/cloud-storage.test.ts:       7/7  PASSED (Dynamic quotas, cloud multi-tenancy, downloads)
- src/tests/subscription.test.ts:        9/9  PASSED (Checkout, payment webhook, plan upgrades, cancellation, history)
- src/tests/s3-storage.test.ts:          PASSED (S3 bucket readiness, presigned URLs)
- src/tests/ai.test.ts:                 12/12 PASSED (Conversation scoping, tenant isolation, Zod validation)
- src/tests/ai-phase3.test.ts:          PASSED (FastAPI RAG contract, async execution)
- src/tests/authorization.test.ts:      14/14 PASSED (IDOR prevention, concurrency locks, negative clamping)
Total: 100% Tests Passed
```

### 7.3 Build & Validation Checks
- `npm run build`: `rimraf dist && tsc` exited with code `0`.
- `npx prisma validate`: The schema at `prisma/schema.prisma` is valid.

---

## 8. Remaining Risks and Mitigations

| Risk Description | Severity | Mitigation Enacted |
|---|---|---|
| PostgreSQL deadlocks under high concurrency with multiple table locks | Low | All transactions lock `users` row strictly first in deterministic order (`SELECT ... FOR UPDATE`), preventing cyclic lock dependencies. |
| Large file uploads consuming disk space before quota check rejects | Low | Fast preliminary quota check performed before reading buffer into memory / disk, followed by the definitive atomic lock check. Max file size limited to 25 MB by Multer. |
| Expired subscriptions retaining direct presigned URLs | Low | Presigned URL route (`GET /:id/presigned-url`) is explicitly subscription-gated and checks `res.locals.subscriptionExpired`. URLs generated prior to expiry expire within 900 seconds (15 minutes). |

---

## 9. Verification & Sign-Off

- **Milestone 2 Scope**: Strict authorization, IDOR protection, BLK-01 resolution, and quota concurrency implemented and verified.
- **Milestone 3 Readiness**: Milestone 2 is completely sealed and verified. The codebase is ready to proceed to Milestone 3 (Document Management Core) upon user instruction.
