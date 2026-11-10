# Technical Specification: Vertex Docs Mobile & AI Document Assistant

**Document Status:** Approved Architecture & Implementation Plan (EGM Phase 3 Blocker-Resolved)  
**Target Monorepo:** `Vertex-Docs-Mobile-App-Development`  
**Author:** Aswin (Vertex Docs Mobile Team)  
**Date:** 2026-11-05  
**Review Status:** **CERTIFIED FOR IMPLEMENTATION (GO)**  

---

## 1. Executive Summary & Objective

This specification establishes the end-to-end architecture, API contracts, security boundaries, and modular implementation roadmap for the **Vertex Docs Mobile** application and its **AI Document Assistant** subsystem.

The system delivers:
1. **Authenticated Mobile Document Management**: Dual-tier storage comprising a device-local **Local Vault** and a secure server-side **Private Cloud Vault** with strictly enforced per-user storage quotas.
2. **Client-Side & Server-Side PDF Manipulation**: Offline merge, split, password protection, page stamping, and decryption.
3. **Retrieval-Augmented Generation (RAG) Document Intelligence**: Conversational search and question-answering strictly grounded in user-owned documents, featuring exact page-level provenance citations (`[Page X]`).
4. **Resilient Asynchronous Background Processing**: Fault-tolerant background worker pipeline powered by PostgreSQL transactional queue concurrency (`FOR UPDATE SKIP LOCKED`) for long-running document ingestion, OCR, map-reduce summarization, and bilingual translation.

---

## 2. System Architecture & Module Responsibilities

```
                                  +-----------------------------+
                                  |    Flutter Mobile Client    |
                                  |   (mobile/ & vertexdoxs/)   |
                                  +--------------+--------------+
                                                 |
                                     HTTPS REST / Bearer JWT
                                                 |
                                  +--------------v--------------+
                                  |     Node.js API Gateway     |
                                  |  (backend / Express + TS)   |
                                  +---+----------+----------+---+
                                      |          |          |
                  Prisma ORM / TCP    |          |          | Internal HTTP / Secret
                                      |          |          |
        +-----------------------------v---+      |      +---v--------------------------------+
        |        PostgreSQL 18            |      |      |     Python AI Microservice         |
        |  - Users & Subscriptions        |      |      |    (ai-service / FastAPI)          |
        |  - Documents & Quotas           |      |      |  - PyMuPDF Extraction & Chunking   |
        |  - Document Chunks & Embeddings |      |      |  - Vector Cosine Similarity (0.15) |
        |  - AI Conversations & Messages  |      |      |  - AsyncOpenAI Grounded Synthesis  |
        |  - AiJob Queue (SKIP LOCKED)    |      |      +------------------------------------+
        +---------------------------------+      |
                      ^                          |
                      | Polling & Lease Locking  | Direct Presigned URLs / S3 SDK
                      |                          |
        +-------------+-------------------+      |      +------------------------------------+
        |  Standalone Node.js Worker      |      +----->|      Private Document Storage      |
        |  (backend/src/worker.ts)        |             |  - Local Vault (Device Filesystem) |
        |  - Background Ingestion & Chunks|             |  - AWS S3 / MinIO Private Bucket   |
        |  - OCR & Bilingual Translation  |             +------------------------------------+
        +---------------------------------+
```

### 2.1 Subsystem Responsibilities & Invariants

#### A. Mobile Client (`mobile/` & `vertexdoxs/`)
- **Framework**: Flutter 3.47.8+ / Dart 3.7+
- **State Management**: Provider architecture across 4 core providers:
  - `AuthProvider`: Manages authentication state, biometric login, and hardware-backed JWT storage (`flutter_secure_storage`).
  - `DocumentProvider`: Manages Local Vault file listing, upload operations, and document deletion.
  - `SubscriptionProvider`: Fetches subscription tiers, initiates Razorpay checkouts, and handles client verification flows.
  - `AiAssistantProvider`: Manages conversation lists, message streaming, citation chip interactions, and PDF page deep-linking.
- **Invariants**:
  - `[LocalVault:quota]` Free users are allotted 100 MiB of local storage space.
  - `[Security:credentials]` Secret keys (`OPENAI_API_KEY`, `INTERNAL_SERVICE_SECRET`, S3 keys) must never be packaged into the client bundle.
  - `[UI:citations]` AI responses must render interactive `CitationChip` widgets that navigate directly to the cited PDF page.

#### B. Node.js API Gateway (`backend/`)
- **Runtime & Stack**: Node.js 24+, Express 5, TypeScript 5+, Prisma ORM 6.4+, PostgreSQL 18
- **Core Responsibilities**:
  - Authentication, password hashing (bcrypt, salt factor 12), and dual-token lifecycle management (15-min JWT access token, 7-day SHA-256 hashed refresh token with replay revocation).
  - Quota enforcement, document metadata management, and S3 presigned URL generation.
  - AI Gateway proxying to the internal Python FastAPI microservice with `X-Internal-Secret` and `X-User-Id` injection.
  - Enqueueing long-running asynchronous AI jobs into `ai_jobs`.
- **Invariants**:
  - `[Auth:isolation]` Every query touching documents, chunks, conversations, or jobs must explicitly include `WHERE user_id = :userId`.
  - `[Envelope:standard]` All REST responses must conform to the universal JSON response envelope `{ success, data, error, timestamp }`.
  - `[Security:secrets]` Microservice secret comparison must utilize constant-time validation (`crypto.timingSafeEqual`).

#### C. Standalone Node.js Worker Process (`backend/src/worker.ts`)
- **Runtime**: Node.js standalone daemon started via `npm run worker`.
- **Core Responsibilities**:
  - Continuously polls `ai_jobs` using PostgreSQL transactional row locking (`SELECT ... FOR UPDATE SKIP LOCKED`).
  - Processes document text ingestion, invokes microservice OCR, summarization, and translation pipelines, and manages chunk persistence.
  - Enforces automatic job lease renewal, retry counts (`attempts`), and terminal failure transitions.
- **Invariants**:
  - `[Queue:concurrency]` Workers must never block or deadlock. Dequeued tasks are leased for 5 minutes (`locked_until = NOW() + INTERVAL '5 minutes'`).
  - `[Queue:idempotency]` Duplicate execution is prevented by verifying active job constraints before processing.

#### D. Python AI Microservice (`ai-service/`)
- **Runtime & Stack**: Python 3.12–3.14, FastAPI, Uvicorn, PyMuPDF (fitz), PyMuPDF4LLM, NumPy, Pydantic v2, `AsyncOpenAI`
- **Core Responsibilities**:
  - PDF document parsing, markdown layout extraction, and 400–800 token chunking with structural provenance tags `<!-- page: X -->`.
  - Asynchronous vector embedding generation via `text-embedding-3-small` (1,536 dimensions).
  - Cosine similarity ranking against candidate chunks with a calibrated similarity cutoff threshold of `0.15`.
  - Grounded answer synthesis using `gpt-4o-mini` with strict system prompt defenses against hallucination and prompt injection.
- **Invariants**:
  - `[Async:event_loop]` All external network calls (OpenAI completions, embeddings) must use `AsyncOpenAI` with `await`. The Uvicorn event loop must never be blocked by synchronous network calls.
  - `[Error:fail_fast]` In production (`ENVIRONMENT=production`), upstream failures (HTTP 429 quota exhaustion, network timeouts) must propagate immediately as structured 503 errors. Silent mock fallbacks are strictly prohibited in production.
  - `[Security:headers]` Inbound requests without a valid `X-Internal-Secret` and `X-User-Id` must be rejected with HTTP 401/400.

---

## 3. Storage Quota & Access Permissions (Resolution of BLK-01)

### 3.1 Architectural Separation: Document Access vs. Cloud Synchronization

The platform enforces a strict separation between **Document Access Permissions** and **Cloud Synchronization Privileges**:

```
+----------------------------------------------------------------------------------------------------+
| STORAGE TIERS & CAPABILITIES MATRIX                                                                |
+---------------------+-------------------+---------------------+------------------+-----------------+
| Storage Plan Tier   | Storage Quota     | Document Management | AI Document QA   | Cloud Sync & S3 |
+---------------------+-------------------+---------------------+------------------+-----------------+
| FREE                | 100 MiB (Default) | Full (Upload/CRUD)  | Full (Single-Doc)| Local Vault Only|
| PRO (₹499/mo)       | 50 GiB            | Full (Upload/CRUD)  | Full + Fast-Lane | Multi-Device S3 |
| ENTERPRISE          | 500 GiB           | Full (Upload/CRUD)  | Full + Priority  | Dedicated Cloud |
+---------------------+-------------------+---------------------+------------------+-----------------+
```

1. **FREE Tier Entitlements**:
   - Every registered user automatically receives 100 MiB (`104,857,600` bytes) of document storage.
   - Free users can upload PDFs, manage their metadata, view documents, and interact with the **AI Document Assistant** for single-document Q&A.
   - Storage is maintained locally in the mobile Local Vault and staged on the backend for vector chunk indexing.
2. **Subscription-Gated Privileges (Cloud Vault Access)**:
   - Premium features require an active subscription (`PRO` or `ENTERPRISE`):
     - Automatic cross-device cloud synchronization (`POST /api/storage/sync`).
     - Persistent cloud backup in dedicated S3 storage tiers (`POST /api/documents/:id/cloud-backup`).
     - Batch multi-document cross-library search.
     - Scanned document OCR and bilingual translation pipelines.
3. **Middleware Scope Correction**:
   - `requireCloudAccess` is **removed** from the global `documentRouter`.
   - `requireCloudAccess` is mounted **exclusively** on premium cloud routes:
     - `POST /api/storage/sync`
     - `POST /api/documents/merge` (server-side heavy merges)
     - `POST /api/ai/documents/:id/ocr`
     - `POST /api/ai/documents/:id/translate`

### 3.2 Server-Side Quota Enforcement Specification

When any user attempts a document upload via `POST /api/documents/upload`, the backend executes the following atomic quota validation algorithm inside `StorageService.validateAndAllocateQuota(userId, incomingFileSizeBytes)`:

```
[Incoming Upload Request]
          |
          v
[Fetch User Record: storageQuotaBytes, storageUsedBytes, storagePlan]
          |
          v
[Compute Projected Usage: storageUsedBytes + incomingFileSizeBytes]
          |
          +---- > Projected Usage > storageQuotaBytes?
          |             |
          |            YES --> REJECT: HTTP 413 Payload Too Large
          |                    {
          |                      "success": false,
          |                      "error": {
          |                        "code": "STORAGE_QUOTA_EXCEEDED",
          |                        "message": "Upload exceeds your 100 MiB storage limit. Upgrade to Pro for 50 GB.",
          |                        "details": { "usedBytes": 98000000, "incomingBytes": 5000000, "quotaBytes": 104857600 }
          |                      }
          |                    }
          v
          NO
          |
[Accept File Upload & Stream to Storage]
          |
          v
[Atomic Prisma Transaction]
  1. Insert Document record.
  2. UPDATE users SET storage_used_bytes = storage_used_bytes + incomingFileSizeBytes WHERE id = userId.
```

When a document is deleted via `DELETE /api/documents/:id`, the storage space is reclaimed atomically:
```sql
UPDATE users
SET storage_used_bytes = GREATEST(0, storage_used_bytes - :fileSizeBytes)
WHERE id = :userId;
```

### 3.3 Test Specifications for Quota & Tier Isolation

- **Test T-QUOTA-01 (Free User Successful Upload)**:
  - *Given*: Authenticated user on `FREE` plan with `storageUsedBytes = 0`.
  - *When*: User uploads a 5 MiB PDF to `POST /api/documents/upload`.
  - *Then*: Returns HTTP 201 Created; `storageUsedBytes` becomes 5,242,880; document is listed in `GET /api/documents`.
- **Test T-QUOTA-02 (Free User Quota Exceeded Rejection)**:
  - *Given*: Authenticated user on `FREE` plan with `storageUsedBytes = 100,000,000` (95.36 MiB).
  - *When*: User uploads an 8 MiB PDF (8,388,608 bytes).
  - *Then*: Returns HTTP 413 Payload Too Large with error code `STORAGE_QUOTA_EXCEEDED`. No file is saved to storage; `storageUsedBytes` remains unchanged.
- **Test T-QUOTA-03 (Free User AI Document Assistant Access)**:
  - *Given*: Authenticated `FREE` user with an uploaded 2 MiB PDF.
  - *When*: User calls `POST /api/ai/documents/:id/ingest` and sends a question to `POST /api/ai/conversations/:id/messages`.
  - *Then*: Returns HTTP 200 OK with grounded answer and citations. User is NOT rejected with 403 Forbidden.
- **Test T-QUOTA-04 (Subscription Restriction Enforcement)**:
  - *Given*: Authenticated user on `FREE` plan.
  - *When*: User calls premium endpoint `POST /api/ai/documents/:id/translate` or `POST /api/storage/sync`.
  - *Then*: Returns HTTP 403 Forbidden with error code `SUBSCRIPTION_REQUIRED`.
- **Test T-QUOTA-05 (Pro User Quota Ceiling)**:
  - *Given*: Authenticated user on `PRO` plan (`storageQuotaBytes = 53,687,091,200`).
  - *When*: User uploads a 20 MiB PDF with 150 MiB already stored.
  - *Then*: Returns HTTP 201 Created; cloud sync permissions granted.

---

## 4. Python Microservice Asynchronous Engine & Error Policies (Resolution of BLK-02)

### 4.1 Asynchronous Runtime Architecture (`AsyncOpenAI`)

To prevent event loop starvation and thread exhaustion, the AI microservice mandates the official asynchronous client `openai.AsyncOpenAI` across all operations in `ai-service/app/services/`:

```python
from openai import AsyncOpenAI
from app.config import settings

class AiServiceProvider:
    def __init__(self):
        self.async_client = AsyncOpenAI(
            api_key=settings.OPENAI_API_KEY,
            timeout=30.0,      # 30-second read timeout
            max_retries=0,     # Retries handled explicitly with jittered backoff
        )

    async def create_embedding(self, text: str) -> list[float]:
        response = await self.async_client.embeddings.create(
            model=settings.EMBEDDING_MODEL,
            input=text,
        )
        return response.data[0].embedding

    async def generate_rag_completion(self, messages: list[dict]) -> tuple[str, int]:
        response = await self.async_client.chat.completions.create(
            model=settings.CHAT_MODEL,
            messages=messages,
            temperature=0.2,
            max_tokens=600,
        )
        answer = response.choices[0].message.content or ""
        tokens = response.usage.total_tokens if response.usage else 0
        return answer, tokens
```

### 4.2 Connection Timeout, Retry & Rate-Limit Handling

```
+----------------------------------------------------------------------------------------------------+
| UPSTREAM ERROR HANDLING & RETRY POLICY                                                             |
+------------------------+------------------+----------------------+---------------------------------+
| Error Condition        | Upstream Status  | Microservice Action  | Gateway / User Status           |
+------------------------+------------------+----------------------+---------------------------------+
| Quota / Rate-Limit     | HTTP 429         | Fail fast, no retry  | HTTP 503 (OpenAiQuotaExhausted) |
| Server Error (5xx)     | HTTP 500, 502,503| 3 retries (exp back) | HTTP 502 (UpstreamError)        |
| Network Timeout        | TimeoutError     | 2 retries (1s, 2s)   | HTTP 504 (AiServiceTimeout)     |
| Invalid Auth / Key     | HTTP 401, 403    | Fail fast, alert log | HTTP 500 (MisconfiguredProvider)|
+------------------------+------------------+----------------------+---------------------------------+
```

#### Detailed Policy Rules:
1. **HTTP 429 Quota Exhaustion & Rate-Limiting**:
   - If OpenAI returns HTTP 429 (e.g. `insufficient_quota` or `rate_limit_exceeded`), the service **fails fast immediately without retries**.
   - Extracts the `Retry-After` header value (defaulting to 30 seconds if omitted).
   - Raises an HTTP exception returning:
     ```json
     {
       "detail": {
         "code": "OPENAI_QUOTA_EXHAUSTED",
         "message": "AI processing quota is currently exhausted. Please retry after the specified window.",
         "retry_after_seconds": 30
       }
     }
     ```
   - Node.js Gateway catches this and returns HTTP 503 to the mobile client with standard `Retry-After: 30` header.
2. **Transient 5xx Errors & Network Flakes**:
   - For HTTP 500, 502, 503, or connection dropouts, the service applies an exponential backoff with full jitter:
     $$T_{\text{wait}} = 2^{\text{attempt}} \times 0.5 + \text{random}(0, 0.5)\quad (\text{seconds})$$
   - Maximum 3 attempts before returning HTTP 502.
3. **Strict Production Mock Prohibition**:
   - The setting `ENABLE_MOCK_FALLBACK` is strictly boolean and defaults to `false`.
   - In production (`ENVIRONMENT=production`), catching an OpenAI error and returning a synthetic answer or mock vector is **strictly prohibited**. Any upstream failure must bubble up as a real error status so observability systems can detect incidents immediately.

---

## 5. Canonical RAG Microservice API Contract (Resolution of BLK-03)

### 5.1 Service Contract Alignment (`Node.js <-> FastAPI`)

The canonical interface for grounded retrieval and question answering is standardized across both `backend/src/lib/ai-client.ts` and `ai-service/app/schemas/models.py`.

#### Endpoint: `POST /rag/query`
- **Security Headers**:
  - `X-Internal-Secret`: Mandatory 256-bit shared internal secret.
  - `X-User-Id`: Mandatory UUID of the authenticated tenant user.
  - `Content-Type`: `application/json`

#### Canonical Request Body Schema:
```json
{
  "$schema": "http://json-schema.org/draft-07/schema#",
  "title": "RagQueryRequest",
  "type": "object",
  "required": ["conversation_id", "document_id", "question", "chunks"],
  "properties": {
    "conversation_id": { "type": "string", "format": "uuid" },
    "document_id": { "type": "string", "format": "uuid" },
    "question": { "type": "string", "minLength": 1, "maxLength": 4000 },
    "chunks": {
      "type": "array",
      "items": {
        "type": "object",
        "required": ["id", "chunk_index", "page_number", "content"],
        "properties": {
          "id": { "type": "string", "format": "uuid" },
          "chunk_index": { "type": "integer", "minimum": 0 },
          "page_number": { "type": "integer", "minimum": 1 },
          "heading": { "type": ["string", "null"] },
          "content": { "type": "string", "minLength": 1 },
          "embedding_json": { "type": ["string", "null"], "description": "Serialized JSON array of 1536 float32 values" }
        }
      }
    }
  }
}
```

#### Canonical Response Body Schema:
```json
{
  "$schema": "http://json-schema.org/draft-07/schema#",
  "title": "RagQueryResponse",
  "type": "object",
  "required": ["answer", "citations", "model_name", "tokens_used", "grounded", "retrieved_chunk_count"],
  "properties": {
    "answer": { "type": "string", "description": "Grounded answer text containing [Page X] tags or formal refusal" },
    "citations": {
      "type": "array",
      "items": {
        "type": "object",
        "required": ["page", "snippet", "confidence"],
        "properties": {
          "page": { "type": "integer", "minimum": 1 },
          "snippet": { "type": "string" },
          "confidence": { "type": "number", "minimum": 0.0, "maximum": 1.0 }
        }
      }
    },
    "model_name": { "type": "string", "example": "gpt-4o-mini" },
    "tokens_used": { "type": "integer", "minimum": 0 },
    "grounded": { "type": "boolean" },
    "retrieved_chunk_count": { "type": "integer", "minimum": 0 }
  }
}
```

### 5.2 Microservice Ingestion Contract: `POST /ingest`

- **Headers**: `X-Internal-Secret`, `X-User-Id`
- **Request**: Multipart Form Data:
  - `document_id`: String (UUID)
  - `file`: Binary PDF file (max 25 MiB, validated `%PDF` magic bytes)
- **Response**:
  ```json
  {
    "document_id": "9b1deb4d-3b7d-4bad-9bdd-2b0d7b3dcb6d",
    "user_id": "c71e9c20-74a4-4a0d-9b51-54cfa22ec011",
    "page_count": 12,
    "total_chunks": 34,
    "ocr_required": false,
    "chunks": [
      {
        "chunk_index": 0,
        "page_number": 1,
        "heading": "Executive Summary",
        "content": "<!-- page: 1 --> This document details...",
        "token_count": 520,
        "is_ocr": false,
        "embedding": [0.0124, -0.0381, 0.0049, "... (1536 floats)"]
      }
    ]
  }
  ```

---

## 6. Background Job Queue & Concurrency Engine (Resolution of BLK-04)

### 6.1 Queue Execution Topology & Architecture

Long-running document operations (multi-page PDF ingestion, OCR, map-reduce summarization, and English-Tamil translation) are executed by a **dedicated standalone Node.js worker process** (`backend/src/worker.ts`), decoupling heavy processing from the API gateway.

```
                           +---------------------------+
                           |    Express API Gateway    |
                           +-------------+-------------+
                                         |
                       Enqueues Job:     | INSERT INTO ai_jobs (status='QUEUED')
                                         v
                           +---------------------------+
                           |  PostgreSQL 18 (ai_jobs)  |
                           +-------------+-------------+
                                         |
     SELECT FOR UPDATE SKIP LOCKED       | Atomically dequeues & locks for 5 mins
                                         v
                           +---------------------------+
                           |  Standalone Worker Daemon |
                           |  (backend/src/worker.ts)  |
                           +------+-------------+------+
                                  |             |
           Stream PDF & Prompts   |             | Invokes Heavy Ops
                                  v             v
             +-----------------------+       +-----------------------+
             | FastAPI /ocr endpoint |       | FastAPI /translate    |
             | (Tesseract / RapidOCR)|       | (English <-> Tamil)   |
             +-----------------------+       +-----------------------+
```

### 6.2 Transactional Queue Primitives (`FOR UPDATE SKIP LOCKED`)

The worker process polls the PostgreSQL database at 2,000ms intervals using an atomic update query with row-level locking:

```sql
-- Atomic Dequeue Query in backend/src/worker.ts
UPDATE ai_jobs
SET status = 'PROCESSING',
    locked_at = NOW(),
    locked_until = NOW() + INTERVAL '5 minutes',
    locked_by = :workerId,
    attempts = attempts + 1,
    updated_at = NOW()
WHERE id = (
  SELECT id FROM ai_jobs
  WHERE (
    status = 'QUEUED' 
    OR (status = 'PROCESSING' AND locked_until < NOW() AND attempts < max_attempts)
  )
  ORDER BY created_at ASC
  FOR UPDATE SKIP LOCKED
  LIMIT 1
)
RETURNING *;
```

#### Queue Concurrency Guarantees:
1. **Zero Deadlocks & Instant Skip**: Multiple worker instances running concurrently bypass locked rows immediately via `SKIP LOCKED`, picking up distinct jobs with zero contention.
2. **Lease Expiration & Crash Recovery**: Every dequeued job is leased for 5 minutes (`locked_until`). If a worker experiences an uncatchable crash (e.g. host reboot or SIGKILL), its lease expires after 5 minutes. The surviving workers automatically reclaim the orphaned job on the next polling cycle.
3. **Heartbeat Lease Renewal**: For long-running operations (e.g. a 100-page OCR job taking 8 minutes), the active worker updates `locked_until = NOW() + INTERVAL '5 minutes'` every 60 seconds while processing.
4. **Retry Limit & Dead-Letter Handling**: If a job fails due to an unhandled exception, `attempts` is incremented. If `attempts >= max_attempts` (default 3), the job transitions permanently to status `FAILED` with `error_message` populated, and no further automatic retries are attempted.
5. **Idempotency & Duplicate Protection**: To prevent duplicate jobs, an index `@@unique([documentId, jobType])` is enforced for active jobs (`WHERE status IN ('QUEUED', 'PROCESSING')`). If an enqueue request arrives for a job already in flight, the gateway returns the existing `jobId` with HTTP 200 OK.

### 6.3 Milestone 4 Asynchronous API Contracts

#### A. Scanned PDF OCR: `POST /api/ai/documents/:id/ocr`
- **Authentication**: `Bearer <jwt>`
- **Request Body**:
  ```json
  {
    "forceOcr": false,
    "language": "eng+tam"
  }
  ```
- **Response `202 Accepted`**:
  ```json
  {
    "success": true,
    "data": {
      "jobId": "e3b0c442-98fc-1c14-9afb-4c8996fb9242",
      "jobType": "OCR",
      "status": "QUEUED",
      "estimatedDurationSeconds": 45
    },
    "timestamp": "2026-11-05T12:00:00Z"
  }
  ```

#### B. Hierarchical Summarization: `POST /api/ai/documents/:id/summarize`
- **Authentication**: `Bearer <jwt>`
- **Request Body**:
  ```json
  {
    "summaryType": "EXECUTIVE", // "EXECUTIVE" | "COMPREHENSIVE" | "ACTION_ITEMS"
    "maxTokens": 1000
  }
  ```
- **Response `202 Accepted`**:
  ```json
  {
    "success": true,
    "data": {
      "jobId": "8f48a45a-2c48-4c15-ae43-bc10420cc8b9",
      "jobType": "SUMMARIZATION",
      "status": "QUEUED",
      "estimatedDurationSeconds": 30
    },
    "timestamp": "2026-11-05T12:00:00Z"
  }
  ```

#### C. Bilingual Translation Pipeline: `POST /api/ai/documents/:id/translate`
- **Authentication**: `Bearer <jwt>` (Requires `PRO` or `ENTERPRISE`)
- **Request Body**:
  ```json
  {
    "sourceLanguage": "en",
    "targetLanguage": "ta"
  }
  ```
- **Response `202 Accepted`**:
  ```json
  {
    "success": true,
    "data": {
      "jobId": "4c8996fb-98fc-1c14-9afb-e3b0c4429242",
      "jobType": "TRANSLATION",
      "status": "QUEUED",
      "estimatedDurationSeconds": 60
    },
    "timestamp": "2026-11-05T12:00:00Z"
  }
  ```

#### D. Polling Job Status: `GET /api/ai/jobs/:id`
- **Response `200 OK`**:
  ```json
  {
    "success": true,
    "data": {
      "jobId": "4c8996fb-98fc-1c14-9afb-e3b0c4429242",
      "jobType": "TRANSLATION",
      "status": "COMPLETED", // "QUEUED" | "PROCESSING" | "COMPLETED" | "FAILED"
      "progress": 100,
      "resultUrl": "https://storage.vertexdocs.app/results/translated_ta_4c8996fb.pdf",
      "errorMessage": null,
      "metadata": {
        "pagesProcessed": 8,
        "tokensConsumed": 4200
      }
    },
    "timestamp": "2026-11-05T12:02:00Z"
  }
  ```

---

## 7. Data Model & Database Schema (Full Synchronization)

The complete PostgreSQL 18 schema managed via Prisma ORM (`backend/prisma/schema.prisma`):

```prisma
datasource db {
  provider = "postgresql"
  url      = env("DATABASE_URL")
}

generator client {
  provider = "prisma-client-js"
}

model User {
  id                    String                    @id @default(uuid())
  email                 String                    @unique
  passwordHash          String                    @map("password_hash")
  fullName              String?                   @map("full_name")
  role                  String                    @default("USER")
  isActive              Boolean                   @default(true) @map("is_active")
  storageQuotaBytes     BigInt                    @default(104857600) @map("storage_quota_bytes") // 100 MiB default
  storageUsedBytes      BigInt                    @default(0) @map("storage_used_bytes")
  storagePlan           String                    @default("FREE") @map("storage_plan")
  subscriptionStatus    String                    @default("FREE") @map("subscription_status")
  subscriptionExpiresAt DateTime?                 @map("subscription_expires_at")
  subscriptionStartDate DateTime?                 @map("subscription_start_date")
  subscriptionEndDate   DateTime?                 @map("subscription_end_date")
  paymentProvider       String?                   @map("payment_provider")
  paymentReference      String?                   @map("payment_reference")
  createdAt             DateTime                  @default(now()) @map("created_at")
  updatedAt             DateTime                  @updatedAt @map("updated_at")

  documents                Document[]
  refreshTokens            RefreshToken[]
  passwordResetTokens      PasswordResetToken[]
  subscriptionTransactions SubscriptionTransaction[]
  aiConversations          AiConversation[]
  documentChunks           DocumentChunk[]
  aiJobs                   AiJob[]

  @@map("users")
}

model Document {
  id             String    @id @default(uuid())
  userId         String    @map("user_id")
  title          String
  fileName       String    @map("file_name")
  originalName   String    @map("original_name")
  mimeType       String    @map("mime_type")
  fileSizeBytes  BigInt    @map("file_size_bytes")
  storagePath    String    @map("storage_path")
  storageKey     String    @unique @default(uuid()) @map("storage_key")
  fileExtension  String?   @map("file_extension")
  checksumSha256 String?   @map("checksum_sha256")
  description    String?
  createdAt      DateTime  @default(now()) @map("created_at")
  updatedAt      DateTime  @updatedAt @map("updated_at")

  user            User             @relation(fields: [userId], references: [id], onDelete: Cascade)
  aiConversations AiConversation[]
  documentChunks  DocumentChunk[]
  aiJobs          AiJob[]

  @@index([userId])
  @@index([storageKey])
  @@map("documents")
}

model RefreshToken {
  id        String   @id @default(uuid())
  tokenHash String   @unique @map("token_hash")
  userId    String   @map("user_id")
  user      User     @relation(fields: [userId], references: [id], onDelete: Cascade)
  expiresAt DateTime @map("expires_at")
  revoked   Boolean  @default(false)
  createdAt DateTime @default(now()) @map("created_at")

  @@index([userId])
  @@map("refresh_tokens")
}

model PasswordResetToken {
  id        String    @id @default(uuid())
  tokenHash String    @map("token_hash")
  userId    String    @map("user_id")
  user      User      @relation(fields: [userId], references: [id], onDelete: Cascade)
  expiresAt DateTime  @map("expires_at")
  used      Boolean   @default(false)
  usedAt    DateTime? @map("used_at")
  createdAt DateTime  @default(now()) @map("created_at")

  @@index([userId])
  @@index([tokenHash])
  @@map("password_reset_tokens")
}

model SubscriptionTransaction {
  id               String   @id @default(uuid())
  userId           String   @map("user_id")
  user             User     @relation(fields: [userId], references: [id], onDelete: Cascade)
  planId           String   @map("plan_id")
  planName         String   @map("plan_name")
  billingCycle     String   @map("billing_cycle")
  amount           Int      @map("amount") // in paise / cents
  currency         String   @default("INR") @map("currency")
  status           String   @default("PENDING") @map("status")
  orderId          String   @unique @map("order_id")
  paymentId        String?  @map("payment_id")
  paymentSignature String?  @map("payment_signature")
  paymentProvider  String   @default("RAZORPAY") @map("payment_provider")
  notes            String?  @map("notes")
  createdAt        DateTime @default(now()) @map("created_at")
  updatedAt        DateTime @updatedAt @map("updated_at")

  @@index([userId])
  @@index([orderId])
  @@index([paymentId])
  @@map("subscription_transactions")
}

model AiConversation {
  id         String      @id @default(uuid())
  userId     String      @map("user_id")
  documentId String?     @map("document_id")
  title      String      @default("New Conversation")
  createdAt  DateTime    @default(now()) @map("created_at")
  updatedAt  DateTime    @updatedAt @map("updated_at")

  user     User        @relation(fields: [userId], references: [id], onDelete: Cascade)
  document Document?   @relation(fields: [documentId], references: [id], onDelete: SetNull)
  messages AiMessage[]

  @@index([userId])
  @@index([documentId])
  @@map("ai_conversations")
}

model AiMessage {
  id             String         @id @default(uuid())
  conversationId String         @map("conversation_id")
  sender         String         // "USER" | "ASSISTANT" | "SYSTEM"
  content        String         @db.Text
  citations      Json?          // Array of { page: number, snippet: string, confidence: number }
  tokensUsed     Int?           @map("tokens_used")
  modelName      String?        @map("model_name")
  status         String         @default("COMPLETED")
  createdAt      DateTime       @default(now()) @map("created_at")

  conversation AiConversation @relation(fields: [conversationId], references: [id], onDelete: Cascade)

  @@index([conversationId])
  @@map("ai_messages")
}

model DocumentChunk {
  id             String    @id @default(uuid())
  documentId     String    @map("document_id")
  userId         String    @map("user_id")
  chunkIndex     Int       @map("chunk_index")
  pageNumber     Int       @map("page_number")
  heading        String?
  content        String    @db.Text
  tokenCount     Int       @default(0) @map("token_count")
  isOcr          Boolean   @default(false) @map("is_ocr")
  embeddingJson  String?   @db.Text @map("embedding_json") // Serialized JSON array of 1536 float32s
  embeddingModel String?   @map("embedding_model")
  createdAt      DateTime  @default(now()) @map("created_at")

  document Document @relation(fields: [documentId], references: [id], onDelete: Cascade)
  user     User     @relation(fields: [userId], references: [id], onDelete: Cascade)

  @@index([documentId])
  @@index([userId])
  @@index([pageNumber])
  @@map("document_chunks")
}

model AiJob {
  id           String    @id @default(uuid())
  userId       String    @map("user_id")
  documentId   String?   @map("document_id")
  jobType      String    @map("job_type") // "INGESTION" | "OCR" | "TRANSLATION" | "CONVERSION" | "SUMMARIZATION"
  status       String    @default("QUEUED") @map("status") // "QUEUED" | "PROCESSING" | "COMPLETED" | "FAILED"
  progress     Int       @default(0)
  resultUrl    String?   @map("result_url")
  errorMessage String?   @map("error_message")
  metadata     Json?
  
  // Transactional Queue Lease Columns (Resolution of BLK-04)
  lockedAt     DateTime? @map("locked_at")
  lockedUntil  DateTime? @map("locked_until")
  lockedBy     String?   @map("locked_by")
  attempts     Int       @default(0) @map("attempts")
  maxAttempts  Int       @default(3) @map("max_attempts")

  createdAt    DateTime  @default(now()) @map("created_at")
  updatedAt    DateTime  @updatedAt @map("updated_at")

  user     User      @relation(fields: [userId], references: [id], onDelete: Cascade)
  document Document? @relation(fields: [documentId], references: [id], onDelete: SetNull)

  @@index([userId])
  @@index([status])
  @@index([documentId])
  @@index([lockedUntil])
  @@map("ai_jobs")
}
```

---

## 8. Complete API Specifications (Section 4 Reconciliation)

### 8.1 Universal Response Envelope

Every REST endpoint adheres to the universal JSON envelope:

```json
// Success Format
{
  "success": true,
  "data": { ... } or [ ... ],
  "timestamp": "2026-11-05T12:00:00.000Z"
}

// Error Format
{
  "success": false,
  "error": {
    "code": "ERROR_CODE_STRING",
    "message": "Human-readable description of error.",
    "details": null or { ... }
  },
  "timestamp": "2026-11-05T12:00:00.000Z"
}
```

### 8.2 Node.js Gateway Route Master Catalog

#### Authentication & User Management
- `POST /api/auth/register` → Body: `{ email, password, fullName }` → `201 Created`
- `POST /api/auth/login` → Body: `{ email, password }` → `200 OK` `{ accessToken, refreshToken, user }`
- `POST /api/auth/refresh` → Body: `{ refreshToken }` → `200 OK` `{ accessToken, refreshToken }`
- `POST /api/auth/logout` → Body: `{ refreshToken }` → `200 OK`
- `GET /api/auth/me` → Headers: `Bearer <jwt>` → `200 OK` `{ user }`
- `POST /api/auth/forgot-password` → Body: `{ email }` → `200 OK`
- `POST /api/auth/reset-password` → Body: `{ token, newPassword }` → `200 OK`

#### Document Management & Storage
- `GET /api/documents` → Headers: `Bearer <jwt>` → `200 OK` `[{ id, title, fileSizeBytes, createdAt }]`
- `POST /api/documents/upload` → Multipart `file`, `title?` → `201 Created` `{ document }`
- `GET /api/documents/:id` → Headers: `Bearer <jwt>` → `200 OK` `{ document }`
- `GET /api/documents/:id/download` → Headers: `Bearer <jwt>` → Streams binary PDF with `Content-Disposition: attachment`
- `GET /api/documents/:id/presigned-url` → Headers: `Bearer <jwt>` → `200 OK` `{ presignedUrl, expiresInSeconds: 300 }`
- `POST /api/documents/merge` → Multipart `files` (max 5 files, 30 MiB total) → `200 OK` `{ mergedDocument }`
- `DELETE /api/documents/:id` → Headers: `Bearer <jwt>` → `200 OK`
- `GET /api/storage/usage` → Headers: `Bearer <jwt>` → `200 OK` `{ usedBytes, quotaBytes, plan, percentUsed }`
- `GET /api/storage/status` → Headers: `Bearer <jwt>` → `200 OK` `{ driver, bucketConfigured }`

#### Subscription & Billing
- `GET /api/subscription/plans` → `200 OK` `[{ id, name, price, quotaBytes, features }]`
- `GET /api/subscription` → Headers: `Bearer <jwt>` → `200 OK` `{ currentPlan, status, expiresAt }`
- `POST /api/subscription/checkout` → Headers: `Bearer <jwt>`, Body: `{ planId, billingCycle }` → `200 OK` `{ orderId, amount, currency, keyId }`
- `POST /api/subscription/verify` → Headers: `Bearer <jwt>`, Body: `{ orderId, paymentId, signature }` → `200 OK` `{ activated: true, plan }`
- `POST /api/subscription/cancel` → Headers: `Bearer <jwt>` → `200 OK` `{ cancelled: true }`
- `GET /api/subscription/history` → Headers: `Bearer <jwt>` → `200 OK` `[{ transactionId, amount, status, date }]`
- `POST /api/subscription/webhook` → Headers: `x-razorpay-signature` → Verifies HMAC SHA-256 signature → `200 OK`

#### AI Assistant Gateway
- `POST /api/ai/documents/:id/ingest` → Initiates ingestion → `202 Accepted` `{ jobId, status: "QUEUED" }`
- `POST /api/ai/conversations` → Body: `{ documentId?, title? }` → `201 Created` `{ conversation }`
- `GET /api/ai/conversations` → Lists active conversations → `200 OK`
- `GET /api/ai/conversations/:id` → Returns conversation messages → `200 OK`
- `DELETE /api/ai/conversations/:id` → Deletes conversation history → `200 OK`
- `POST /api/ai/conversations/:id/messages` → Body: `{ content }` → Evaluates RAG query → `200 OK` `{ userMessage, assistantMessage, citations }`
- `GET /api/ai/jobs/:id` → Checks background AI job status → `200 OK` `{ jobId, status, progress, resultUrl, errorMessage }`
- `POST /api/ai/documents/:id/ocr` → Enqueues OCR job → `202 Accepted` `{ jobId }`
- `POST /api/ai/documents/:id/summarize` → Enqueues summarization job → `202 Accepted` `{ jobId }`
- `POST /api/ai/documents/:id/translate` → Enqueues translation job → `202 Accepted` `{ jobId }`

#### System Diagnostics
- `GET /api/health` → `200 OK` `{ status: "healthy", service: "vertex-docs-backend", uptimeSeconds, database: "connected" }`

---

## 9. Implementation Roadmap & Verification Matrix

```
+----------------------------------------------------------------------------------------+
| Milestone 1: Core Foundation & Hardening (Completed)                                   |
| - PostgreSQL 18 schema & Prisma migrations verified                                    |
| - JWT Auth & SHA-256 Refresh Token Rotation                                            |
| - Local Vault storage & Subscription plan screens                                      |
+----------------------------------------------------------------------------------------+
                                           |
+------------------------------------------v---------------------------------------------+
| Milestone 2: AI Document Assistant RAG Engine (Completed)                              |
| - Python FastAPI microservice architecture                                             |
| - PyMuPDF extraction with page boundary preservation                                   |
| - Semantic chunking (400-800 tokens) & OpenAI embeddings                               |
| - Grounded answer generation with page citations [Page X]                              |
| - Node.js AI Gateway proxying & Flutter Chat UI                                        |
+----------------------------------------------------------------------------------------+
                                           |
+------------------------------------------v---------------------------------------------+
| Milestone 3: Live AI Verification & Blocker Remediation (CURRENT - CERTIFIED FOR DEV)   |
| - Unblock Free tier upload & single-document AI Q&A within 100 MiB quota (BLK-01)      |
| - Migrate microservice to AsyncOpenAI with fail-fast HTTP 429 policies (BLK-02)        |
| - Deploy canonical { chunks: [...] } RAG interface schema (BLK-03)                     |
| - Live OpenAI API key verification (text-embedding-3-small & gpt-4o-mini)              |
| - Verification of multi-user tenant isolation on live endpoints                        |
+----------------------------------------------------------------------------------------+
                                           |
+------------------------------------------v---------------------------------------------+
| Milestone 4: Advanced Document Intelligence & Transactional Queue                     |
| - Standalone Node.js worker daemon (backend/src/worker.ts) with SKIP LOCKED (BLK-04)   |
| - Scanned PDF OCR integration via RapidOCR/Tesseract                                   |
| - Document summarization (map-reduce over chunk hierarchy)                             |
| - Bilingual translation pipeline (English <-> Tamil)                                   |
+----------------------------------------------------------------------------------------+
```

### Automated Subsystem Verification Commands

```bash
# Backend Verification (TypeScript compile, Lint, Unit & Integration Tests)
cd backend && npm run build && npm test

# AI Microservice Verification (Pytest with AsyncOpenAI & Schema tests)
cd ai-service && .venv\Scripts\python.exe -m pytest tests -v

# Mobile Client Verification (Flutter static analysis & widget tests)
cd mobile && flutter analyze && flutter test
```
