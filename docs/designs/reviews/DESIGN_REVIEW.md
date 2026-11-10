# System Architecture & Design Review: Vertex Docs Mobile

**Project:** Vertex Docs Mobile & AI Document Assistant  
**Repository:** `Vertex-Docs-Mobile-App-Development`  
**Review Type:** Elephant-Goldfish Model (EGM) Phase 2 Architecture Review  
**Auditor Personas:** Hostile Design Critic (`egm-design`), Skeptical Architect (`egm-zoom-out`), Technical Quality Auditor (`egm-codebase-details`)  
**Date:** 2026-11-05  
**Review Status:** Completed  

---

## 1. Executive Summary

This architecture review critically evaluates the system design, component boundaries, scalability bottlenecks, and failure resilience of the **Vertex Docs Mobile** application and its dedicated Python **AI Microservice**. 

The architecture currently distributes responsibilities across:
1. **Flutter Mobile Client** (`mobile/` and `vertexdoxs/`): UI, local vault storage, and offline PDF tools.
2. **Node.js Gateway** (`backend/`): TypeScript Express REST API, JWT authentication, PostgreSQL 18 persistence, and S3 proxying.
3. **Python AI Microservice** (`ai-service/`): FastAPI, PyMuPDF extraction, semantic chunking, embedding generation, and RAG Q&A synthesis.

While the conceptual separation of concerns is clear, deep technical auditing has exposed severe architectural antipatterns, event loop starvation, unscalable data relays, and memory exhaustion hazards that prevent high-concurrency production operation.

---

## 2. Design Review Findings

```
+----------------------------------------------------------------------------------------------------+
| SEVERITY BREAKDOWN                                                                                 |
+----------------------------------------------------------------------------------------------------+
| CRITICAL: 2 findings | HIGH: 4 findings | MEDIUM: 3 findings | LOW: 1 finding                      |
+----------------------------------------------------------------------------------------------------+
```

---

### Finding DES-01: Python Async Event Loop Starvation via Synchronous OpenAI SDK
* **Severity**: Critical
* **Affected Scope**: `ai-service/app/services/rag.py#L180-L195`, `ai-service/app/api/chat.py#L10-L35`
* **Evidence**:
  In `ai-service/app/services/rag.py`:
  ```python
  class RagService:
      def __init__(self):
          if settings.has_openai:
              self.client = OpenAI(api_key=settings.OPENAI_API_KEY)  # Synchronous client!
          else:
              self.client = None

      async def answer_query(self, question: str, candidates: list[ChunkCandidate], ...):
          ...
          # Invoking synchronous network blocking call inside an async coroutine
          response = self.client.chat.completions.create(
              model=settings.CHAT_MODEL,
              messages=messages,
              temperature=0.2,
              max_tokens=600,
          )
  ```
  `chat.py` declares an `async def query_rag(...)` route running directly on Uvicorn's single-threaded `asyncio` event loop.
* **Impact**:
  The call to `OpenAI.chat.completions.create()` is a synchronous, blocking network I/O call. While waiting for OpenAI's API response (typically 1.5 to 8.0 seconds for `gpt-4o-mini`), the entire Python event loop is completely frozen.
  During this window:
  - All incoming HTTP requests to `/health`, `/ingest`, and `/rag/query` are stalled in Uvicorn's socket backlog.
  - Heartbeats fail, causing orchestrators (Kubernetes/Docker health checks) to mark the service dead and trigger cascading container restarts under modest load.
* **Recommended Solution**:
  1. Migrate to the official asynchronous client `openai.AsyncOpenAI` in `ai-service/app/services/rag.py`:
     ```python
     from openai import AsyncOpenAI

     self.async_client = AsyncOpenAI(api_key=settings.OPENAI_API_KEY)
     # In coroutine:
     response = await self.async_client.chat.completions.create(...)
     ```
  2. Alternatively, offload synchronous embedding and completion calls to worker threads via `anyio.to_thread.run_sync(...)` or `asyncio.to_thread(...)`.
* **Verification Method**:
  Run Apache Bench / Autocannon concurrent benchmark: 5 concurrent `/rag/query` requests while firing `/health` probes at 100ms intervals. Verify that `/health` latency remains under 10ms.

---

### Finding DES-02: Microservice Chat Relay Antipattern & Redundant Serialization Bottleneck
* **Severity**: Critical
* **Affected Scope**: `backend/src/services/ai.service.ts#L220-L260`, `backend/src/lib/ai-client.ts#L140-L180`, `ai-service/app/services/retrieval.py#L18-L76`
* **Evidence**:
  On every single chat message in `backend/src/services/ai.service.ts`:
  1. Node.js executes `prisma.documentChunk.findMany({ where: { documentId: conversation.documentId } })`, loading all chunk rows into V8 memory.
  2. For every chunk, it parses stringified JSON from PostgreSQL: `embedding_json: chunk.embeddingJson`.
  3. Node.js constructs a huge HTTP JSON payload containing all chunks and their serialized 1,536-dimensional float vectors (approx. 10–15 KB per chunk). For a 100-page PDF with 300 chunks, this payload is 3.5 to 5.0 MB!
  4. Node.js sends this multi-megabyte payload over HTTP to FastAPI via `POST /rag/query`.
  5. Python re-parses the multi-megabyte JSON body, executes `json.loads(candidate.embedding_json)` for every chunk, creates NumPy arrays, computes dot products, and picks the top 5 chunks.
* **Impact**:
  - Catastrophic internal network egress and JSON serialization overhead: 3–5 MB transferred over HTTP per single-line question.
  - Latency penalty of 200–800ms purely spent on JSON parsing in Node.js and Python.
  - Memory thrashing in both runtimes.
  - An in-memory dot product between 50 and 300 chunks takes less than $0.3\text{ ms}$ using a raw typed array (`Float32Array`) directly in Node.js!
* **Recommended Solution**:
  1. **Short-Term (Architectural Simplification)**: If keeping in-memory retrieval, let Node.js or Python handle the whole retrieval step without relaying raw embeddings across the microservice boundary. Better yet: pass only the question embedding from Python back to Node, or let Node query the chunks.
  2. **Production Standard (pgvector)**: Enable PostgreSQL `pgvector`. Ingestion stores `vector(1536)` in PostgreSQL. Node.js only requests `ai-service` to generate an embedding for the user's question (a lightweight 2 KB payload). Node.js then runs an indexed native query:
     ```sql
     SELECT id, page_number, heading, content
     FROM document_chunks
     WHERE document_id = $1 AND user_id = $2
     ORDER BY embedding <=> $3::vector
     LIMIT 5;
     ```
     Only the winning 5 chunks (2 KB) are sent to `ai-service` for LLM synthesis.
* **Verification Method**:
  Measure payload size and latency on a 50-page document before and after. Verify payload drops from 2.5 MB to 3 KB, and Q&A roundtrip latency drops by $> 400\text{ ms}$.

---

### Finding DES-03: S3 Proxying via Node.js Gateway Incurring Double Bandwidth & V8 Saturation
* **Severity**: High
* **Affected Scope**: `backend/src/services/storage.service.ts#L100-L135`, `backend/src/controllers/document.controller.ts#L50-L75`
* **Evidence**:
  In `backend/src/controllers/document.controller.ts`:
  ```typescript
  // GET /api/documents/:id/download
  export async function download(req: Request, res: Response) {
      const stream = await storageService.getFileStream(doc.storageKey);
      stream.pipe(res);
  }
  ```
  The backend proxies all document binary streams from AWS S3 (or MinIO) through the Node.js Express process back down to the mobile client.
* **Impact**:
  - **Double Bandwidth Costs**: Cloud providers charge full data egress when Node.js pulls from S3 and egress again when Node.js streams to mobile clients.
  - **Process Saturation**: Streaming large 50–100 MB files through Node.js consumes socket handles and V8 event loop throughput, degrading API gateway responsiveness for critical auth and metadata endpoints.
  - Note: Although `backend/src/routes/document.routes.ts` defines `GET /:id/presigned-url`, neither the mobile app nor the primary download workflows utilize it.
* **Recommended Solution**:
  1. Standardize on direct S3 presigned download URLs with short expiration (e.g., 5 minutes).
  2. Mobile client requests a presigned URL via `GET /api/documents/:id/presigned-url` and downloads directly from S3/CloudFront CDN, completely bypassing the backend server.
  3. Reserve streaming proxy strictly for local filesystem storage in development (`NODE_ENV=development`).
* **Verification Method**:
  Run a network inspection on the mobile download workflow; verify downloads proceed directly from storage origin (S3/MinIO) without hitting Express bandwidth.

---

### Finding DES-04: V8 Process Out-of-Memory (OOM) Hazard During Multi-PDF Merge
* **Severity**: High
* **Affected Scope**: `backend/src/controllers/document.controller.ts#L22-L25`, `backend/src/middlewares/upload.middleware.ts#L1-L30`
* **Evidence**:
  In `backend/src/routes/document.routes.ts`:
  ```typescript
  // POST /api/documents/merge
  documentRouter.post("/merge", pdfUpload.array("files", 20), DocumentController.merge);
  ```
  `pdfUpload` uses Multer with memory storage (`multer.memoryStorage()`).
  Uploading 20 PDF files of up to 25 MB each buffers up to $500\text{ MB}$ of raw binary buffers simultaneously in Node's V8 heap.
  `pdf-lib` then parses all 20 PDF documents in memory at once:
  ```typescript
  const mergedPdf = await PDFDocument.create();
  for (const file of req.files) {
      const pdf = await PDFDocument.load(file.buffer); // Allocates AST for entire PDF in heap
  }
  ```
* **Impact**:
  Under concurrent user usage (just 2 or 3 simultaneous merge requests), Node.js memory easily exceeds the default 1.4 GB V8 heap limit (`--max-old-space-size`), triggering an uncatchable process crash (`FATAL ERROR: Ineffective mark-compacts near heap limit Allocation failed - JavaScript heap out of memory`).
* **Recommended Solution**:
  1. Restrict the merge endpoint: limit to a maximum of 5 files and a combined total size of 30 MB.
  2. Use temporary disk storage (`multer.diskStorage()`) rather than memory buffers.
  3. Offload multi-file merges to background worker jobs (`AiJob` / job queue) or process them client-side in Flutter using native PDF libraries (`pdf` / `syncfusion_flutter_pdf`), which Vertex Docs already implements in the mobile Local Vault!
* **Verification Method**:
  Simulate 3 concurrent POST requests with ten 15 MB PDFs. Confirm zero V8 crashes and heap usage remaining under 300 MB.

---

### Finding DES-05: Absence of Transactional Queue Concurrency Primitives (`FOR UPDATE SKIP LOCKED`)
* **Severity**: High
* **Affected Scope**: `backend/prisma/schema.prisma#L183-L200`, `backend/src/services/ai.service.ts#L40-L70`
* **Evidence**:
  `AiJob` model schema definition:
  ```prisma
  model AiJob {
    id           String   @id @default(uuid())
    userId       String   @map("user_id")
    documentId   String?  @map("document_id")
    jobType      String   @map("job_type")
    status       String   @default("QUEUED")
    progress     Int      @default(0)
    errorMessage String?  @map("error_message")
    resultUrl    String?  @map("result_url")
    metadata     Json?
    createdAt    DateTime @default(now()) @map("created_at")
    updatedAt    DateTime @updatedAt @map("updated_at")
    ...
  }
  ```
  The table lacks `locked_at`, `locked_until`, `locked_by`, `attempts`, and `max_attempts`.
* **Impact**:
  - When scaling from 1 backend instance to multiple worker instances, workers querying `WHERE status = 'QUEUED'` will pick up the exact same job concurrently, executing duplicate OCR, ingestion, or translation operations.
  - If a worker crashes during processing, the job remains stuck in `PROCESSING` forever ("zombie job") with no lease timeout or automatic retry mechanism.
* **Recommended Solution**:
  1. Add concurrency columns to `AiJob`:
     ```prisma
     lockedAt    DateTime? @map("locked_at")
     lockedUntil DateTime? @map("locked_until")
     lockedBy    String?   @map("locked_by")
     attempts    Int       @default(0)
     maxAttempts Int       @default(3) @map("max_attempts")
     ```
  2. Implement atomic job dequeue using PostgreSQL native row locking:
     ```sql
     UPDATE ai_jobs
     SET status = 'PROCESSING',
         locked_at = NOW(),
         locked_until = NOW() + INTERVAL '5 minutes',
         locked_by = $1,
         attempts = attempts + 1
     WHERE id = (
       SELECT id FROM ai_jobs
       WHERE status = 'QUEUED' OR (status = 'PROCESSING' AND locked_until < NOW() AND attempts < max_attempts)
       ORDER BY created_at ASC
       FOR UPDATE SKIP LOCKED
       LIMIT 1
     )
     RETURNING *;
     ```
* **Verification Method**:
  Spawn two parallel worker scripts polling the job queue. Enqueue 20 jobs. Verify each job is executed exactly once without race conditions, and simulate a SIGKILL on a worker to verify automatic job lease reclamation after expiration.

---

### Finding DES-06: Premature Vector Infrastructure Complexity vs Dataset Realities
* **Severity**: High
* **Affected Scope**: `docs/designs/concepts_brief.md#L89-L99`, `docs/designs/vertex_docs_mobile_spec.md#L313`
* **Evidence**:
  `spec.md` states:
  *Milestone 4: Migrate embedding column from stringified JSON to PostgreSQL pgvector with HNSW indexing.*
  However, in Vertex Docs Mobile, Q&A is scoped to **a single document** selected by the user (`conversation.documentId` foreign key). A typical document contains between 5 and 50 pages, yielding only 20 to 200 chunks.
* **Impact**:
  Building HNSW indexes over a table where queries are strictly filtered by `WHERE document_id = :id` is counterproductive:
  - HNSW graph indexes require thousands of vectors to construct meaningful graph navigations.
  - HNSW performs poorly when combined with restrictive tenant or document equality filters (`WHERE document_id = ...`), often degrading to full sequential scans anyway.
  - Building external vector DB integrations (Pinecone/Milvus) adds massive infrastructure cost and operational overhead for trivial 100-vector searches.
* **Recommended Solution**:
  - For single-document RAG ($N < 500$ chunks): A simple flat cosine distance query in PostgreSQL (`ORDER BY embedding <=> $1 LIMIT 5`) takes $< 2\text{ ms}$ with zero special index overhead.
  - Only introduce IVFFlat or HNSW indexing when supporting library-wide multi-document search across thousands of pages per tenant.
* **Verification Method**:
  Benchmark PostgreSQL execution plan (`EXPLAIN ANALYZE`) for 200 chunks with flat vector scan vs HNSW. Compare execution time and memory footprint.

---

### Finding DES-07: Ingestion Pipeline Synchronous Blocking Antipattern
* **Severity**: Medium
* **Affected Scope**: `backend/src/controllers/ai.controller.ts#L45-L65`, `backend/src/services/ai.service.ts#L60-L110`
* **Evidence**:
  Although `spec.md` Section 4.1 claims `POST /ai/documents/:id/ingest` returns `{ jobId, chunkCount, status }`, the actual implementation in `backend/src/controllers/ai.controller.ts` calls `await aiService.ingestDocument(...)` synchronously.
  Node.js downloads the PDF, sends it to `ai-service/app/api/ingest.py`, waits for PyMuPDF text extraction, chunking, and $N$ OpenAI embedding API calls, and then inserts chunks into Prisma—all before returning HTTP 200.
* **Impact**:
  For documents $> 20$ pages, this HTTP request takes 15–45 seconds. Mobile clients frequently encounter HTTP socket read timeouts (standard 30s timeout), leading to duplicate ingestion attempts and broken user experience.
* **Recommended Solution**:
  Make ingestion truly asynchronous:
  1. `POST /api/ai/documents/:id/ingest` creates an `AiJob` with status `QUEUED` and immediately returns `202 Accepted` with `{ jobId: "..." }`.
  2. Background worker processes the document in the background and updates `progress` (0–100%).
  3. Mobile polls `GET /api/ai/jobs/:id` or receives a WebSocket/FCM push notification when ready.
* **Verification Method**:
  Submit a 40-page PDF to `/ingest`. Verify response returns in $< 100\text{ ms}$ with HTTP 202, and job status transitions to `COMPLETED` asynchronously.

---

### Finding DES-08: Dual Mobile Codebase Redundancy & Directory Drift
* **Severity**: Medium
* **Affected Scope**: `mobile/` vs `vertexdoxs/`
* **Evidence**:
  The repository contains two complete Flutter client trees:
  - `mobile/lib/app.dart` (61 lines)
  - `vertexdoxs/lib/app.dart` (61 lines)
* **Impact**:
  Engineers updating UI or bug fixes in one directory leave the other out-of-sync. CI/CD test commands differ between documents (`cd mobile` vs `cd vertexdoxs`), creating deployment drift and verification confusion.
* **Recommended Solution**:
  Establish a single canonical mobile directory (e.g., consolidate into `mobile/`), archive or remove `vertexdoxs/`, and update root `.gitignore` and build scripts.
* **Verification Method**:
  Verify single Flutter project directory with `flutter analyze` passing at root.

---

### Finding DES-09: Unbounded PyMuPDF Extraction Memory Footprint on Scanned PDFs
* **Severity**: Medium
* **Affected Scope**: `ai-service/app/services/extraction.py#L20-L55`
* **Evidence**:
  In `ai-service/app/services/extraction.py`, `fitz.open(file_path)` and `pymupdf4llm.to_markdown(...)` load the complete document into memory.
  If a user uploads a high-resolution 100-page scanned PDF (e.g. 80 MB file), PyMuPDF decompresses all raster bitmap streams simultaneously, consuming up to 1.2 GB of RAM in the Python process.
* **Impact**:
  Causes Linux OOM killer (`SIGKILL 9`) to abruptly terminate the Uvicorn worker process, dropping all in-flight requests.
* **Recommended Solution**:
  1. Validate page count and file raster density prior to full extraction: `doc.page_count <= 100`.
  2. Process extraction iteratively page-by-page using `doc.load_page(i)` and release page memory after chunking rather than calling `pymupdf4llm.to_markdown()` on the entire document at once.
* **Verification Method**:
  Feed a 75 MB raster-heavy PDF into `extract_text_by_pages()`. Verify maximum Python process RSS memory stays below 250 MB.

---

### Finding DES-10: Inconsistent Internal Service Secret Verification
* **Severity**: Low
* **Affected Scope**: `ai-service/app/security/auth.py#L12-L28`
* **Evidence**:
  In `ai-service/app/security/auth.py`:
  ```python
  if x_internal_secret != settings.INTERNAL_SERVICE_SECRET:
      raise HTTPException(status_code=401, detail="Invalid internal service secret.")
  ```
  The string comparison uses standard Python `!=` rather than a constant-time comparison.
* **Impact**:
  Theoretical timing side-channel attack on the internal microservice secret if exposed to non-isolated networks.
* **Recommended Solution**:
  Use `secrets.compare_digest(x_internal_secret, settings.INTERNAL_SERVICE_SECRET)` for constant-time cryptographic validation.
* **Verification Method**:
  Inspect code diff in `ai-service/app/security/auth.py`.

---

## 3. Summary & Architectural Next Steps

| Finding ID | Title | Severity | Blocker for Phase 3? |
|---|---|---|---|
| **DES-01** | Python Async Event Loop Starvation via Synchronous OpenAI SDK | Critical | **Yes** |
| **DES-02** | Microservice Chat Relay Antipattern & Redundant Serialization | Critical | **Yes** |
| **DES-03** | S3 Proxying via Node.js Gateway Incurring Double Bandwidth | High | No (Milestone 4) |
| **DES-04** | V8 Process Out-of-Memory Hazard During Multi-PDF Merge | High | No (Milestone 4) |
| **DES-05** | Absence of Transactional Queue Concurrency Primitives | High | **Yes** (For Background Workers) |
| **DES-06** | Premature Vector Infrastructure Complexity vs Dataset Realities | High | No (Architectural Alignment) |
| **DES-07** | Ingestion Pipeline Synchronous Blocking Antipattern | Medium | No (Milestone 4) |
| **DES-08** | Dual Mobile Codebase Redundancy & Directory Drift | Medium | No (Repository Cleanup) |
| **DES-09** | Unbounded PyMuPDF Extraction Memory on Scanned PDFs | Medium | No (Milestone 4) |
| **DES-10** | Inconsistent Internal Service Secret Verification | Low | No (Code Hygiene) |
