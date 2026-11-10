# Concepts Brief: Vertex Docs Mobile End-to-End System Evolution

**Author:** Aswin (Vertex Docs Mobile Team)  
**Status:** Aligned Hypothesis / Upstream Brainstorming Brief  
**Date:** 2026-11-05  
**Target Monorepo:** `Vertex-Docs-Mobile-App-Development`  

---

## 1. Problem Statement

Vertex Docs Mobile currently provides a functional foundation across three layers:
1. Flutter mobile app (`mobile/` and `vertexdoxs/`) with local vault storage, offline PDF utilities, and subscription plan screens.
2. Node.js Express backend (`backend/`) with JWT authentication, PostgreSQL 18 persistence, and S3-compatible private document storage.
3. Python FastAPI microservice (`ai-service/`) for PyMuPDF text extraction, chunking, and grounded RAG query responses.

However, the application faces key architectural boundaries and incomplete capabilities:
- **Asynchronous Long-Running Task Processing:** Heavy document operations (OCR on scanned documents, multi-page summarization, Tamil/English translation, file conversion) are modeled as synchronous requests or unfulfilled job statuses in `AiJob` without a resilient background worker queue.
- **Vector Search Scalability:** Document chunk embeddings are serialized into raw JSON strings (`document_chunks.embedding_json`) and retrieved via in-memory Python calculations rather than indexed database nearest-neighbor search (`pgvector`).
- **Offline / Cloud Storage Disconnect:** The Free tier Local Vault operates strictly on device storage (100 MB), while the Pro tier (5 GB) utilizes private cloud storage without an explicit bidirectional synchronization and conflict-resolution protocol.
- **Client-Backend Contract Drift:** API payloads and response structures are maintained manually across TypeScript Zod schemas and Dart data models, introducing risk of schema mismatch during feature iteration.

---

## 2. Current Implementation Inventory

```
+-----------------------------------------------------------------------------------+
| Flutter Mobile Client (vertexdoxs / mobile)                                       |
| - State Management: Provider (Auth, Document, Storage, Subscription, AI Assistant)|
| - Storage: flutter_secure_storage (tokens), Local Vault directory (100 MB limit)  |
| - PDF Engine: syncfusion_flutter_pdf (merge, split, stamp, password protect)      |
+-----------------------------------------+-----------------------------------------+
                                          | HTTPS / REST (Bearer JWT)
+-----------------------------------------v-----------------------------------------+
| Node.js Express Gateway (backend)                                                 |
| - Auth: Access token (15m), Refresh token (7d) with rotation & revocation         |
| - Persistence: Prisma ORM over PostgreSQL 18 (users, documents, ai_jobs, etc.)    |
| - Storage: Local disk fallback + Amazon S3 SDK client (@aws-sdk/client-s3)        |
| - Gateway Proxy: Forwards /api/ai requests with X-Internal-Secret & X-User-Id     |
+-----------------------------------------+-----------------------------------------+
                                          | HTTP / Internal Secret
+-----------------------------------------v-----------------------------------------+
| Python FastAPI AI Microservice (ai-service)                                       |
| - Extraction: PyMuPDF + PyMuPDF4LLM with strict page preservation                 |
| - Chunking: Semantic paragraph-based chunker (400-800 tokens) with page markers   |
| - Search: In-memory cosine similarity retriever                                   |
| - LLM & Embeddings: text-embedding-3-small + gpt-4o-mini (with mock fallbacks)    |
+-----------------------------------------------------------------------------------+
```

---

## 3. Missing Modules & Structural Gaps

1. **Job Queue Worker Subsystem (`backend/src/workers/` or Redis/BullMQ / PG Queue)**
   - Need: Asynchronous lifecycle execution for `AiJob` (status: `QUEUED` -> `PROCESSING` -> `COMPLETED` / `FAILED`).
   - Missing: Persistent queue mechanism for background PDF processing, OCR execution, translation, and large document summarization.

2. **Scanned PDF OCR Integration (`ai-service/app/services/ocr.py`)**
   - Need: Extraction from non-text PDFs where `ocr_required == True`.
   - Missing: OCR engine (e.g. Tesseract or RapidOCR) integrated into the extraction pipeline.

3. **Multi-Page Translation & Full Document Summarizer**
   - Need: Translation between English and Tamil, plus complete document executive summary generation.
   - Missing: Dedicated translation and recursive map-reduce summarization services.

4. **Database Vector Indexing (`pgvector` Integration)**
   - Need: Sub-millisecond ANN vector search directly within PostgreSQL.
   - Missing: Prisma schema migration to activate the `vector` extension and replace raw stringified JSON with indexed vector columns.

5. **Client-Server Contract Typing**
   - Need: Single source of truth for REST payloads.
   - Missing: Automated schema generation or OpenAPI contract export to Dart models.

---

## 4. Evaluated Alternatives

### A. Background Job Queue Architecture
* **Alternative 1 (PostgreSQL-backed Transactional Queue via Graphile Worker / pg-boss)**
  * *Trade-off:* Reuses existing PostgreSQL 18 instance with zero additional operational infrastructure or external daemon containers. Provides transactional safety (jobs committed in the same database transaction as user uploads).
  * *Drawback:* Polling overhead on database at extreme scales (>10k jobs/sec), though well within single-digit-thousand mobile app requirements.
* **Alternative 2 (Redis + BullMQ)**
  * *Trade-off:* Ultra-high throughput and sub-millisecond job scheduling.
  * *Rejection Rationale:* Requires introducing and maintaining a separate Redis container and persistence configuration, adding operational complexity before volume justifies it.
* **Selection:** PostgreSQL-backed queue or in-process database-polled worker pool to maintain infrastructure simplicity.

### B. Embedding Vector Persistence
* **Alternative 1 (PostgreSQL pgvector Extension)**
  * *Trade-off:* Keeps embeddings, document metadata, chunks, and permissions co-located in the same ACID-compliant database. Enables tenant-isolated queries (`WHERE user_id = $1 ORDER BY embedding <=> $2 LIMIT 5`).
  * *Drawback:* Requires the PostgreSQL host to have the `vector` extension compiled/installed.
* **Alternative 2 (External Vector Database - Pinecone / Qdrant / Milvus)**
  * *Rejection Rationale:* Increases external service cost, complicates tenant data isolation, and introduces cross-service data synchronization risks.
* **Alternative 3 (Current Python In-Memory Retrievable JSON Chunks)**
  * *Trade-off:* Zero database extensions needed.
  * *Rejection Rationale:* Unscalable for documents beyond hundreds of pages or multiple concurrent active user sessions.
* **Selection:** Transition to `pgvector` when extension is available, maintaining backward-compatible JSON fallback.

---

## 5. Security & Isolation Invariants

1. **Strict Tenant Data Isolation**: Every chunk, job, and conversation record MUST carry a foreign key reference to `userId`. Node.js and PostgreSQL enforce authorization at the database query level (`WHERE user_id = :userId`).
2. **Zero Leaked Credentials**: Secret keys (`OPENAI_API_KEY`, `INTERNAL_SERVICE_SECRET`, S3 secret keys, JWT secret) MUST NEVER be passed to or accessible by the mobile client.
3. **Untrusted Document Content**: All text extracted from uploaded user documents is treated as untrusted input. The AI prompt injection defense enforces that document excerpts cannot override system instructions.
4. **Token Security**: Access tokens expire in 15 minutes; refresh tokens are stored as SHA-256 hashes in PostgreSQL and rotated upon single use.
