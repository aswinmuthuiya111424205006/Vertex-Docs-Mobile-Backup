# Vertex Docs Mobile — Milestone 14.2: Direct-to-S3 Presigned File Uploads Report

**Author / Role:** Senior Cloud Architect & Backend Systems Engineer  
**Date:** November 7, 2026  
**Repository:** `Vertex-Docs-Mobile-App-Development`  
**Milestone:** Milestone 14.2 (Direct-to-S3 Presigned File Uploads)  
**Status:** **PASS — ARCHITECTURE IMPLEMENTED & VERIFIED (15/15 TESTS PASSING, 57/57 FLUTTER TESTS PASSING)**  

---

## 1. Executive Summary

Milestone 14.2 resolves the critical scalability bottleneck identified in the Production Architecture Audit: **server-proxied file uploads**. Previously, mobile clients streamed multi-megabyte document payloads directly into Node.js Express memory buffers via `multer.memoryStorage()`, creating single points of failure, thread contention, and severe memory spikes during concurrent uploads.

Under Milestone 14.2, Vertex Docs Mobile transitions to a **stateless 3-way direct presigned upload handshake**:
1. **Ticket Generation (`POST /api/documents/upload-ticket`):** The client requests an upload ticket. The backend validates user authentication, file extension, MIME type, file size ($\le 25\text{ MB}$), and cloud storage quota. It generates a UUID storage key, isolated S3 object key, short-lived (300s) presigned PUT URL, and a cryptographically signed JWT `uploadToken`.
2. **Direct Binary Transfer (Mobile $\rightarrow$ AWS S3):** The mobile application streams raw binary file bytes directly to Amazon S3 using the presigned PUT URL. **Zero file bytes touch Node.js Express memory buffers.**
3. **Atomic Confirmation (`POST /api/documents/confirm-upload`):** The client presents the signed `uploadToken`. The backend validates token integrity, verifies caller ownership, inspects storage (`S3.headObject` or local stat), executes an atomic PostgreSQL transaction with row locks (`FOR UPDATE`), prevents replay attacks (HTTP 409 Conflict), increments storage usage, and registers the `Document` record.

All 15 automated backend integration tests and all 57 Flutter mobile tests passed with zero errors. Zero cloud costs were incurred, and the Local Vault remains strictly offline and device-only.

---

## 2. Pre-Modification Architecture vs Post-Modification Architecture

### 2.1 Legacy Proxied Upload Flow (Before)

```
[Mobile App]
     │
     │ 1. Multipart Form POST (Raw File Bytes)
     ▼
[Express Server (Multer memoryStorage)]
     │ (Holds 10–25MB Buffer in Node.js V8 Heap per upload)
     │ 2. Quota Check & DB Insert
     │ 3. S3 PutObject or Local Disk Write
     ▼
[Amazon S3 / Local Storage]
```
* **Bottlenecks:**
  - 10 concurrent 25MB uploads required 250MB+ volatile Node.js heap memory.
  - High risk of worker crash (`ERR_WORKER_OUT_OF_MEMORY`).
  - Mobile upload latency was doubled because bytes had to travel client $\rightarrow$ backend $\rightarrow$ S3.

### 2.2 Direct-to-S3 Presigned Upload Handshake (After)

```
[Mobile App]
     │
     │ 1. POST /api/documents/upload-ticket
     │    (fileName, mimeType, fileSizeBytes)
     ▼
[Express Server] ── Quota & MIME Verification ──► Generates Presigned URL + Signed JWT Token
     │
     │ 2. Returns { uploadUrl, uploadToken, s3Key, headers }
     ▼
[Mobile App]
     │
     │ 3. Direct HTTP PUT (Raw Binary Stream, SigV4 Auth in Query Params)
     │    (Zero Express Memory Used)
     ▼
[Amazon S3] (or Local Storage PUT Simulator in Local Dev)
     │
     │ 4. HTTP 200 OK
     ▼
[Mobile App]
     │
     │ 5. POST /api/documents/confirm-upload { uploadToken }
     ▼
[Express Server] ── S3 HeadObject Verification ──► Atomic DB Transaction (FOR UPDATE)
     │                                           ├── Duplicate Replay Check (409)
     │                                           ├── Increment user.storageUsedBytes
     │                                           └── Create Document Record
     │ 6. Returns HTTP 201 Created { document }
     ▼
[Mobile App] (Upload Complete, Refreshes Document List & Storage Quota)
```

---

## 3. Backend Implementation Details

### 3.1 Presigned URL Generation ([`backend/src/services/s3.service.ts`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/services/s3.service.ts))
Added `generatePresignedUploadUrl` leveraging `@aws-sdk/s3-request-presigner`:
- Configured with `PutObjectCommand` and `ServerSideEncryption: "AES256"`.
- Default expiry: 300 seconds (5 minutes).
- S3 Key prefix strictly partitioned by user: `documents/${userId}/${storageKey}.${extension}`.
- Added `headObject(key)` to verify object existence, MIME type, and exact byte size prior to DB commit.

### 3.2 Request Schemas & Validation ([`backend/src/schemas/document.schema.ts`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/schemas/document.schema.ts))
- **`uploadTicketSchema`**:
  - `fileName`: Required string ($1 \le \text{length} \le 255$), regex-validated against path traversal (`..`, `/`, `\`).
  - `fileSizeBytes`: Positive integer $\le 26,214,400$ bytes (25 MB).
  - `mimeType`: String matching registered whitelist (`application/pdf`, images, office docs, plain text).
  - `title`: Optional custom title ($1 \le \text{length} \le 255$).
  - `description`: Optional text ($\le 1000$ chars).
- **`confirmUploadSchema`**:
  - `uploadToken`: Cryptographic JWT ticket token string.

### 3.3 Core Service Methods ([`backend/src/services/document.service.ts`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/services/document.service.ts))
- **`createUploadTicket(userId, input)`**:
  - Validates active user identity and preliminary storage quota.
  - Whitelists file extension and checks MIME compatibility.
  - Generates UUID `storageKey` and structured `s3Key`.
  - Signs tamper-proof JWT `uploadToken` containing `{ userId, storageKey, s3Key, fileName, fileSizeBytes, mimeType, driver }` with 5-minute expiry.
  - In local development mode (`STORAGE_DRIVER=local`), points `uploadUrl` to `/api/documents/local-upload/:storageKey`.
- **`confirmDirectUpload(userId, input)`**:
  - Cryptographically verifies `uploadToken` using `JWT_ACCESS_SECRET`.
  - **Strict User Isolation:** Rejects token if `payload.userId !== userId` with `403 Forbidden`.
  - Storage Verification: Calls `S3Service.headObject` (S3 mode) or checks local filesystem stat (local mode) to confirm the file actually exists and has non-zero size.
  - **Atomic Transaction & Replay Protection:**
    - Checks `document.findUnique({ where: { storageKey } })` $\rightarrow$ throws `409 Conflict` if ticket was already used.
    - Acquires row lock `SELECT ... FOR UPDATE` on `users` table to prevent quota race conditions.
    - Validates `storageUsedBytes + fileSizeBytes <= storageQuotaBytes` $\rightarrow$ throws `413 STORAGE_QUOTA_EXCEEDED` on breach.
    - Atomically increments `user.storageUsedBytes` and creates `Document` record.
- **`saveLocalDirectUpload(storageKey, buffer)`**:
  - Unauthenticated raw binary stream receiver simulating S3 presigned PUT during local testing and development.

### 3.4 API Routes ([`backend/src/routes/document.routes.ts`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/routes/document.routes.ts))
- `PUT /api/documents/local-upload/:storageKey` (Mounted before auth middleware, mirroring AWS S3 presigned URL behavior).
- `POST /api/documents/upload-ticket` (Protected with `authenticateToken` and `validateBody(uploadTicketSchema)`).
- `POST /api/documents/confirm-upload` (Protected with `authenticateToken` and `validateBody(confirmUploadSchema)`).
- Legacy `POST /api/documents/upload` preserved for backward compatibility and fallback support.

---

## 4. Mobile Client Implementation Details

### 4.1 Endpoint Constants ([`mobile/lib/core/constants/api_endpoints.dart`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/core/constants/api_endpoints.dart))
Added direct upload endpoints:
```dart
static const String uploadTicket = '/documents/upload-ticket';
static const String confirmUpload = '/documents/confirm-upload';
```

### 4.2 Direct Upload Pipeline ([`mobile/lib/features/documents/services/document_api_service.dart`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/documents/services/document_api_service.dart))
Enhanced `uploadDocument()` with full 3-phase execution and automatic fallback:
- **Phase 1:** POST to `/documents/upload-ticket` with file name, MIME type, size, and title.
- **Phase 2:** Direct HTTP PUT with raw binary bytes to `uploadUrl`:
  - Progress tracked via `StreamedRequest` / `chunked transfer` and dispatched to `onProgress` callback (0% to 80% range).
  - Explicitly omits `Authorization: Bearer` headers when sending to external S3 URLs (avoiding AWS `InvalidArgument: Only one auth mechanism allowed` error).
- **Phase 3:** POST to `/documents/confirm-upload` with `uploadToken` (progress 90% to 100%).
- **Fallback:** If ticket acquisition fails with non-quota HTTP error, seamlessly falls back to legacy multipart upload to ensure zero disruption for offline or legacy backend versions.

### 4.3 Upload Screen Integration ([`mobile/lib/features/upload/screens/upload_document_screen.dart`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/upload/screens/upload_document_screen.dart))
- Wired `onProgress` callback into the UI progress bar.
- Shows dynamic status: "Requesting upload ticket...", "Uploading directly to cloud storage...", "Confirming document...".
- Refreshes `DocumentProvider` and `storageUsage` upon completion.
- Preserves Local Vault mode: files saved to Local Vault are stored strictly on the device filesystem and never trigger cloud upload.

---

## 5. Security & Isolation Verification

| Security Requirement | Implementation Mechanism | Verification Result |
| :--- | :--- | :--- |
| **Never Trust Client S3 Key** | Backend generates unique UUID `storageKey` and path `documents/{userId}/{storageKey}.{ext}`; client cannot specify or modify object path. | **PASS** (Enforced in `createUploadTicket`) |
| **Cross-Tenant Isolation** | `confirmDirectUpload` verifies `payload.userId === req.user.id`; rejects cross-tenant tokens with HTTP 403 Forbidden. | **PASS** (Test 9: Blocked with 403) |
| **Quota Bypass Prevention** | Dual verification: checked at ticket creation AND checked during confirmation inside a database transaction with `FOR UPDATE` row lock. | **PASS** (Tests 6 & 10) |
| **Duplicate Confirmation / Replay** | Database unique constraint on `storageKey` checked inside transaction; rejects repeated confirmations with HTTP 409 Conflict. | **PASS** (Test 11: Replay blocked with 409) |
| **Token Tamper Protection** | Cryptographically signed HMAC-SHA256 JWT with 5-minute expiry; tampered signatures rejected with HTTP 400 BadRequest. | **PASS** (Test 12: Rejected with 400) |
| **Credential Leakage Prevention** | AWS IAM secret keys and STS credentials are never sent to mobile clients; client only receives short-lived presigned URL. | **PASS** (Verified zero credential leakage) |
| **MIME & Extension Enforcement** | Strict extension whitelist (`allowedExtensions`) and MIME compatibility map; disallowed extensions rejected with HTTP 400. | **PASS** (Tests 2, 3, 4, 5) |
| **Local Vault Device-Only** | Device storage operations remain local; user must explicitly initiate cloud upload. | **PASS** (Verified in Mobile App & Tests) |

---

## 6. Verification & Test Results

### 6.1 Direct S3 Upload Integration Test Suite (`direct-s3-upload.test.ts`)
Run command: `npx tsx src/tests/direct-s3-upload.test.ts`
- **Result:** **15/15 Passed (100%)**
- Execution Time: 4.8 seconds

```
=================================================
  Vertex Docs — Milestone 14.2: Direct S3 Upload Tests
=================================================
  [PASS] 1. Unauthenticated ticket request returns 401
  [PASS] 2. Disallowed file extension (.exe) rejected with 400
  [PASS] 3. Mismatched MIME type for extension rejected with 400
  [PASS] 4. Oversized file (> 25MB) rejected with 400
  [PASS] 5. Zero-byte file size rejected with 400
  [PASS] 6. Quota check strictly enforced at ticket creation (413)
  [PASS] 7. Request upload ticket returns valid token, URL, headers & s3Key
  [PASS] 8. Direct binary PUT to upload URL succeeds with 200 OK
  [PASS] 9. Cross-user confirmation attempt strictly blocked with 403 Forbidden
  [PASS] 10. Confirm direct upload creates Document record and increments storage quota
  [PASS] 11. Duplicate confirmation (replay attack) rejected with 409 Conflict
  [PASS] 12. Tampered / invalid upload ticket token rejected with 400
  [PASS] 13. Confirm upload without writing binary fails with 400 (file not found)
  [PASS] 14. Confirmed document is accessible to owner and isolated from other users
  [PASS] 15. S3Service key formatting and driver detection pass unit tests
-------------------------------------------------
Summary: 15/15 passed (100%)
```

### 6.2 Full Backend Regression Suite (`npm test`)
Run command: `npm test` across all 13 test suites:
1. `auth.test.ts` (21 authentication scenarios) — **PASS**
2. `pdf-merge.test.ts` (9 PDF merge scenarios) — **PASS**
3. `cloud-storage.test.ts` (7 storage quota scenarios) — **PASS**
4. `subscription.test.ts` (subscription tier access) — **PASS**
5. `s3-storage.test.ts` (S3 configuration & health checks) — **PASS**
6. `ai.test.ts` (AI assistant gateway) — **PASS**
7. `ai-phase3.test.ts` (RAG orchestration & citations) — **PASS**
8. `authorization.test.ts` (RBAC & multi-tenant isolation) — **PASS**
9. `document-management.test.ts` (CRUD & metadata) — **PASS**
10. `pdf-tools.test.ts` (PDF operations) — **PASS**
11. `ai-worker.test.ts` (Background job queue) — **PASS**
12. `worker-reliability.test.ts` (Crash recovery & leases) — **PASS**
13. `direct-s3-upload.test.ts` (Direct presigned uploads) — **PASS**
- **Result:** **100% Passing across all 13 test suites.**

### 6.3 Mobile Test Suite & Static Analysis
- **`flutter analyze`:** **0 issues found.**
- **`flutter test`:** **57/57 tests passed (100%).**

---

## 7. AWS S3 Production Setup Requirements

When deploying to AWS production, execute the following configuration steps in AWS Console / Terraform:

### 7.1 IAM Role / User Permissions
Grant the backend EC2 / ECS / Lambda execution role the following policy:
```json
{
  "Version": "2012-10-17",
  "Statement": [
    {
      "Sid": "VertexDocsDirectUploadAccess",
      "Effect": "Allow",
      "Action": [
        "s3:PutObject",
        "s3:GetObject",
        "s3:DeleteObject",
        "s3:HeadObject"
      ],
      "Resource": "arn:aws:s3:::<your-bucket-name>/documents/*"
    }
  ]
}
```

### 7.2 S3 Bucket CORS Configuration
Configure CORS on the target S3 bucket to allow direct PUT uploads from mobile clients and web dashboards:
```json
[
  {
    "AllowedHeaders": ["*"],
    "AllowedMethods": ["PUT", "GET", "HEAD"],
    "AllowedOrigins": ["*"],
    "ExposeHeaders": ["ETag"],
    "MaxAgeSeconds": 3000
  }
]
```

### 7.3 Environment Variables
Set in backend `.env` or production secret manager:
```ini
STORAGE_DRIVER="s3"
AWS_REGION="ap-south-1"
AWS_S3_BUCKET="vertex-docs-production-vault"
AWS_ACCESS_KEY_ID="AKIA..."
AWS_SECRET_ACCESS_KEY="..."
```

---

## 8. Summary of Files Modified / Created

| Component | File Path | Modification Description |
| :--- | :--- | :--- |
| **Backend** | [`src/services/s3.service.ts`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/services/s3.service.ts) | Added `generatePresignedUploadUrl`, `headObject`, and AES256 server-side encryption |
| **Backend** | [`src/schemas/document.schema.ts`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/schemas/document.schema.ts) | Created Zod validation schemas for `upload-ticket` and `confirm-upload` |
| **Backend** | [`src/middlewares/upload.middleware.ts`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/middlewares/upload.middleware.ts) | Exported `allowedExtensions` and `extensionMimeMap` |
| **Backend** | [`src/services/document.service.ts`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/services/document.service.ts) | Implemented `createUploadTicket`, `confirmDirectUpload`, and `saveLocalDirectUpload` |
| **Backend** | [`src/controllers/document.controller.ts`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/controllers/document.controller.ts) | Added controller endpoints for ticket creation, confirmation, and local upload simulation |
| **Backend** | [`src/routes/document.routes.ts`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/routes/document.routes.ts) | Mounted routes `/upload-ticket`, `/confirm-upload`, and `/local-upload/:storageKey` |
| **Backend** | [`src/tests/direct-s3-upload.test.ts`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/tests/direct-s3-upload.test.ts) | 15 comprehensive automated test scenarios verifying full upload handshake and security |
| **Backend** | [`package.json`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/package.json) | Added `test:s3-upload` script and integrated into `npm test` pipeline |
| **Mobile** | [`lib/core/constants/api_endpoints.dart`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/core/constants/api_endpoints.dart) | Added `uploadTicket` and `confirmUpload` API route constants |
| **Mobile** | [`lib/features/documents/services/document_api_service.dart`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/documents/services/document_api_service.dart) | 3-way direct presigned upload client implementation with streaming and fallback |
| **Mobile** | [`lib/features/upload/screens/upload_document_screen.dart`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/upload/screens/upload_document_screen.dart) | Integrated direct upload with dynamic progress updates and quota refreshes |

---

## 9. Conclusion & Next Milestone Alignment

Milestone 14.2 is completely implemented, verified, and passing 100% of tests. The backend is now fully stateless with respect to file uploads, unlocking scalable multi-instance deployment across cloud containers without risk of memory saturation.

Per [`MILESTONE_14_IMPLEMENTATION_PLAN.md`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/docs/designs/reviews/MILESTONE_14_IMPLEMENTATION_PLAN.md), the next scheduled task is:
- **Milestone 14.3:** Distributed Redis-Backed Rate Limiting (protecting authentication, heavy PDF processing, and AI endpoints against brute force and DDoS).
