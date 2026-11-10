# Milestone 5: Advanced Document Intelligence — Baseline Pre-Implementation Report

**Project:** Vertex Docs Mobile App & Cloud Vault Backend  
**Date:** 2026-11-05  
**Review Type:** Pre-Implementation Architectural Gap Analysis & Baseline Inspection  
**Scope:** Phase 4 — Milestone 5: Advanced Document Intelligence  
**Status:** **INSPECTION COMPLETE — READY FOR IMPLEMENTATION**

---

## 1. Context & Objectives

Milestones 1 through 4 have established the core foundation of Vertex Docs Mobile:
1. **Milestone 1 (Database & Authentication):** Argon2/bcryptjs password hashing, JWT access/refresh token rotation, email verification, and password reset workflows (21/21 passed).
2. **Milestone 2 (Authorization & Multi-Tenancy):** Tenant isolation with strict document ownership scoping (`WHERE userId = :userId`), unblocking FREE tier users from basic document access (BLK-01 resolution), and enforcing cloud-only subscriptions for premium capabilities (14/14 passed).
3. **Milestone 3 (Document Management Core):** Multipart file upload with MIME validation, 100 MiB Free tier quota accounting with atomic row locking (`SELECT ... FOR UPDATE`), paginated document listing, metadata inspection, inline preview, streaming download, and resilient deletion (18/18 passed).
4. **Milestone 4 (PDF Tools & Processing):** Complete server-side and local utility suite for PDF merge, split, page extraction, reordering, rotation, stream compression, and metadata extraction, protected with bounded memory guards and ownership validation (17/17 passed).

The objective of **Milestone 5: Advanced Document Intelligence** is to implement the end-to-end AI document intelligence and background worker engine:
1. **Background Worker Architecture:** Standalone worker daemon (`backend/src/worker.ts`, `npm run worker`) using PostgreSQL transactional dequeue (`SELECT ... FOR UPDATE SKIP LOCKED`), 5-minute lease duration, heartbeats, retry handling (max 3 attempts), crash recovery, and idempotent execution.
2. **Document Extraction & OCR Pipeline:** Page-by-page text extraction with PyMuPDF/PyMuPDF4LLM, whitespace normalization, semantic chunking (400–800 tokens) with provenance tags (`<!-- page: X -->`), and scanned document OCR fallback.
3. **Embeddings & Vector Search:** 1536-dimensional embeddings with `text-embedding-3-small`, strict multi-tenant ownership filtering (`userId`), and cosine similarity retrieval with a calibrated 0.15 threshold.
4. **RAG Q&A Engine:** Grounded response synthesis via `gpt-4o-mini` with exact page citations (`[Page X]`), conversation history retention, prompt injection defenses, and strict refusal handling when evidence is absent (*"I cannot find this information in the provided document."*).
5. **Asynchronous AI Job Endpoints:** `POST /api/ai/documents/:id/ocr`, `POST /api/ai/documents/:id/summarize`, `POST /api/ai/documents/:id/translate`, and status polling via `GET /api/ai/jobs/:id`.

---

## 2. Pre-Implementation Inspection & Existing Codebase Audit

### 2.1 Git Working Tree & Branch
- **Branch:** `main` (up to date with `origin/main`).
- **Clean Execution State:** All existing 10 backend test suites (100+ assertions) and all 57 Flutter widget/unit tests pass with 0 errors; `flutter analyze` reports 0 issues; `npm run build` compiles with 0 errors.

### 2.2 Prisma Schema & Database Models (`backend/prisma/schema.prisma`)
- **Existing Models:**
  - `Document`: `id`, `userId`, `title`, `fileName`, `originalName`, `mimeType`, `fileSizeBytes`, `storagePath`, `storageKey`, `fileExtension`, `checksumSha256`, `description`.
  - `DocumentChunk`: `id`, `documentId`, `userId`, `chunkIndex`, `pageNumber`, `heading`, `content`, `tokenCount`, `isOcr`, `embeddingJson`, `embeddingModel`, `createdAt`.
  - `AiConversation`: `id`, `userId`, `documentId`, `title`, `createdAt`, `updatedAt`.
  - `AiMessage`: `id`, `conversationId`, `sender`, `content`, `citations`, `tokensUsed`, `modelName`, `status`, `createdAt`.
  - `AiJob`: `id`, `userId`, `documentId`, `jobType`, `status`, `progress`, `resultUrl`, `errorMessage`, `metadata`, `createdAt`, `updatedAt`.
- **Gaps Identified in `AiJob`:**
  - Per approved specification Section 3.1 and Resolution of BLK-04 in `BLOCKER_RESOLUTION_REPORT.md`, `AiJob` requires transactional queue lease columns:
    - `lockedAt` (`DateTime? @map("locked_at")`)
    - `lockedUntil` (`DateTime? @map("locked_until")`)
    - `lockedBy` (`String? @map("locked_by")`)
    - `attempts` (`Int @default(0) @map("attempts")`)
    - `maxAttempts` (`Int @default(3) @map("max_attempts")`)
  - A new Prisma migration must be generated and applied to PostgreSQL 18 to add these columns.

### 2.3 Backend API Gateway (`backend/src/`)
- **Existing Components:**
  - `backend/src/services/ai.service.ts`: Implements conversation creation, listing, retrieval, deletion, synchronous RAG proxy, and synchronous `ingestDocument`.
  - `backend/src/controllers/ai.controller.ts`: Controllers for conversation CRUD, sending messages, single document ingestion, and getting job status.
  - `backend/src/routes/ai.routes.ts`: Routes for `/conversations`, `/conversations/:id/messages`, `/jobs/:id`, and `/documents/:id/ingest`.
  - `backend/src/lib/ai-client.ts`: Canonical HTTP client interacting with the FastAPI microservice (`/health`, `/ingest`, `/rag/query`).
- **Gaps Identified:**
  - **No Standalone Background Worker:** `backend/src/worker.ts` does not exist; no `"worker"` script in `package.json`.
  - **Missing Async Job Submission Endpoints:** Endpoints for `POST /api/ai/documents/:id/ocr`, `POST /api/ai/documents/:id/summarize`, and `POST /api/ai/documents/:id/translate` are missing from `ai.routes.ts` and `ai.controller.ts`.
  - **Queue Scheduling in Ingestion:** Ingestion currently executes synchronously inside the HTTP request cycle rather than being offloaded or enqueued when desired for large documents.

### 2.4 Python FastAPI Microservice (`ai-service/`)
- **Existing Components:**
  - `ai-service/app/services/extraction.py`: Page-by-page PDF extraction using PyMuPDF and PyMuPDF4LLM.
  - `ai-service/app/services/chunking.py`: Chunker with 400–800 token targets and `<!-- page: X -->` tags.
  - `ai-service/app/services/embeddings.py`: `OpenAIEmbeddingProvider` using `AsyncOpenAI` and `MockEmbeddingProvider` fallback.
  - `ai-service/app/services/retrieval.py`: NumPy cosine similarity search with 0.15 threshold.
  - `ai-service/app/services/rag.py`: RAG query execution.
  - `ai-service/app/api/ingest.py`: PDF upload, text extraction, chunking, and embedding generation.
  - `ai-service/app/api/chat.py`: `/rag/query` endpoint with `X-Internal-Secret` and `X-User-Id` validation.
- **Gaps Identified:**
  - **BLK-02 Violation in `rag.py`:** Line 3 imports synchronous `OpenAI` and line 181 executes synchronous `self.client.chat.completions.create(...)` inside `async def answer_query`. This blocks the Uvicorn asyncio event loop during live LLM calls. Must be upgraded to `AsyncOpenAI` with `await self.client.chat.completions.create(...)`.
  - **Connection Timeout & Retry Configuration:** Missing explicit 5.0s connect and 30.0s read timeouts on `AsyncOpenAI`.
  - **HTTP 429 Handling:** Upstream quota exhaustion must fail fast with HTTP 503 `OPENAI_QUOTA_EXHAUSTED` in production.
  - **Missing Microservice Job Endpoints:** No endpoints for `/ocr`, `/summarize`, or `/translate`.

### 2.5 Flutter Mobile Client (`mobile/`)
- **Existing Components:**
  - `AiChatScreen`, `AiAssistantProvider`, `AiApiService`, `AttachedDocumentCard`, `ChatBubble`, `CitationChip`.
  - Models: `AiConversationModel`, `AiMessageModel`, `PageCitationModel`.
  - UI renders page citation badges and modal sheets displaying cited snippets.
- **Gaps Identified:**
  - Provider and UI need complete state tracking for async AI job polling (`AiJob` progress indicator for OCR/summarization).

---

## 3. Implementation Plan & Execution Sequence

```
+---------------------------------------------------------------------------------------------------------+
| MILESTONE 5 EXECUTION WORKFLOW                                                                          |
+------------------------------------+--------------------------------------------------------------------+
| 1. Database Schema Update          | Add locked_at, locked_until, locked_by, attempts, max_attempts    |
|                                    | to AiJob in Prisma & migrate PostgreSQL 18                         |
+------------------------------------+--------------------------------------------------------------------+
| 2. AI Microservice Refactor        | Fix BLK-02: AsyncOpenAI in rag.py, 5s/30s timeouts,               |
|                                    | HTTP 429 fail-fast, add /ocr, /summarize, /translate endpoints    |
+------------------------------------+--------------------------------------------------------------------+
| 3. Standalone Worker Daemon        | Create backend/src/worker.ts with FOR UPDATE SKIP LOCKED,         |
|                                    | 5-min lease, heartbeats, 3-attempt retry, crash recovery          |
+------------------------------------+--------------------------------------------------------------------+
| 4. Backend Gateway Async Endpoints | Add POST /ocr, POST /summarize, POST /translate, enqueue AiJobs    |
|                                    | with requireCloudAccess, update AiClient                           |
+------------------------------------+--------------------------------------------------------------------+
| 5. Automated Testing & Validation  | Concurrency tests (SKIP LOCKED), lease expiry recovery,            |
|                                    | RAG grounding & citations, multi-tenant IDOR defense               |
+------------------------------------+--------------------------------------------------------------------+
| 6. Final Certification & Report    | Run npm build, npm test, flutter analyze/test,                     |
|                                    | generate MILESTONE_5_DOCUMENT_INTELLIGENCE_REPORT.md               |
+------------------------------------+--------------------------------------------------------------------+
```

---

## 4. Verification Checkpoint

- Baseline report approved.
- All pre-existing test suites verified passing before edits.
- Clear technical contract established for worker leasing and async AI job processing.
