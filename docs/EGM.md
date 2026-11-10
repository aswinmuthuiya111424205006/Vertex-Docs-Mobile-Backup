# Vertex Docs Mobile — Monorepo Architecture Blueprint (EGM Hay)

This document establishes the Elephant-and-Goldfish Model (EGM) interface contracts, invariants, and side effects across the three core tiers of the Vertex Docs Mobile repository.

---

## 1. Subsystem Index

```
Vertex-Docs-Mobile-App-Development/
├── mobile/       [Component: Flutter Mobile Client]
├── backend/      [Component: Node.js / Express / Prisma API Gateway & Standalone Worker]
├── ai-service/   [Component: Python FastAPI AI Microservice]
└── docs/         [System Specifications, Security & Architecture]
    └── designs/
        ├── vertex_docs_mobile_spec.md
        ├── concepts_brief.md
        └── reviews/
```

---

## 2. Component Contracts

### 2.1 Backend API Gateway & Worker (`backend/`)

* **Primary Stack**: Node.js 24, Express 5, TypeScript 5, Prisma ORM 6.4, PostgreSQL 18
* **Public Interface**:
  - `POST /api/auth/register`, `POST /api/auth/login`, `POST /api/auth/refresh`, `POST /api/auth/logout`, `GET /api/auth/me`
  - `GET /api/documents`, `POST /api/documents/upload`, `GET /api/documents/:id`, `GET /api/documents/:id/preview`, `GET /api/documents/:id/download`, `GET /api/documents/:id/presigned-url`, `DELETE /api/documents/:id`
  - `POST /api/documents/merge`, `POST /api/documents/split`, `POST /api/documents/extract`, `POST /api/documents/reorder`, `POST /api/documents/rotate`, `POST /api/documents/compress`, `POST /api/documents/metadata`, `GET /api/documents/:id/metadata`
  - `GET /api/storage/usage`, `GET /api/storage/status`
  - `GET /api/subscription/plans`, `GET /api/subscription`, `POST /api/subscription/checkout`, `POST /api/subscription/verify`, `POST /api/subscription/cancel`, `POST /api/subscription/webhook`
  - `POST /api/ai/conversations`, `GET /api/ai/conversations`, `GET /api/ai/conversations/:id`, `DELETE /api/ai/conversations/:id`, `POST /api/ai/conversations/:id/messages`
  - `POST /api/ai/documents/:id/ingest`, `GET /api/ai/jobs/:id`, `POST /api/ai/documents/:id/ocr`, `POST /api/ai/documents/:id/summarize`, `POST /api/ai/documents/:id/translate`
* **Invariants**:
  - `[auth.middleware:requireAuth]` Rejects unauthenticated requests with HTTP 401.
  - `[subscription.middleware:cloud_access]` Rejects un-subscribed users ONLY on premium routes (`POST /api/storage/sync`, `POST /api/ai/documents/:id/translate`). FREE tier users are permitted to upload and query within their 100 MiB quota.
  - `[quota:enforcement]` Server enforces 100 MiB quota for FREE users and rejects overflows with HTTP 413 `STORAGE_QUOTA_EXCEEDED`.
  - `[document.service:ownership]` Queries enforce `WHERE user_id = :userId`. Cross-user access returns HTTP 404.
  - `[worker:concurrency]` Background worker dequeues jobs via PostgreSQL `SELECT ... FOR UPDATE SKIP LOCKED` with 5-minute lease locking (`locked_until`).
* **Side Effects**:
  - Inserts/updates records in PostgreSQL 18 (`users`, `documents`, `ai_messages`, `ai_jobs`, etc.).
  - Writes/deletes binary files in `./uploads/` or private AWS S3 bucket.
* **Verification Command**:
  ```bash
  cd backend && npm run build && npm test
  ```

---

### 2.2 Mobile Client (`mobile/` & `vertexdoxs/`)

* **Primary Stack**: Flutter 3.47.8, Dart
* **Public Interface**:
  - State Providers: `AuthProvider`, `DocumentProvider`, `SubscriptionProvider`, `AiAssistantProvider`
  - Screens: `SplashScreen`, `LoginScreen`, `RegisterScreen`, `ForgotPasswordScreen`, `DashboardScreen`, `DocumentsScreen`, `WordEditorScreen`, `UploadDocumentScreen`, `PdfToolsScreen`, `AiChatScreen`, `UpgradeToProScreen`, `ComparePlansScreen`, `ManageSubscriptionScreen`, `SubscriptionExpiredScreen`
* **Invariants**:
  - `[flutter_secure_storage]` Access and refresh tokens are stored in hardware-backed secure storage.
  - `[LocalVault]` Free tier storage is capped strictly at 100 MiB on device filesystem.
  - `[CitationChip]` RAG assistant responses display clickable page number badges linking to cited document pages.
* **Side Effects**:
  - Reads and writes PDF files on device local filesystem.
  - Sends HTTPS requests to Node.js backend gateway.
* **Verification Command**:
  ```bash
  cd mobile && flutter analyze && flutter test
  ```

---

### 2.3 Python AI Microservice (`ai-service/`)

* **Primary Stack**: Python 3.12–3.14, FastAPI, Uvicorn, PyMuPDF, PyMuPDF4LLM, NumPy, Pydantic, `AsyncOpenAI`
* **Public Interface**:
  - `POST /ingest` (Extracts layout markdown, generates semantic chunks, returns embeddings)
  - `POST /rag/query` (Retrieves top-k chunks by cosine similarity [0.15 threshold], synthesizes grounded answer with citations)
  - `POST /ocr` (Extracts scanned document text via OCR)
  - `POST /summarize` (Hierarchical map-reduce summarization)
  - `POST /translate` (Bilingual English-Tamil translation)
  - `GET /health` (Reports service status and OpenAI provider configuration)
* **Invariants**:
  - `[async:event_loop]` All LLM and embedding operations utilize `AsyncOpenAI` with `await`. Synchronous network blocking is strictly prohibited.
  - `[errors:fail_fast]` In production (`ENVIRONMENT=production`), upstream HTTP 429 quota exhaustion immediately returns HTTP 503. Mock fallbacks are strictly prohibited.
  - `[security:internal_auth]` Rejects requests without valid `X-Internal-Secret` with HTTP 401 using constant-time digest comparison.
  - `[security:user_id]` Rejects requests without `X-User-Id` header with HTTP 400.
  - `[extraction:page_numbers]` Preserves 1-indexed original PDF page numbers and prepends `<!-- page: X -->` tags to all chunks.
  - `[rag:grounding]` Refuses ungrounded questions with: *"I cannot find this information in the provided document."*
* **Side Effects**:
  - Computes vector embeddings and LLM completions via `AsyncOpenAI`.
* **Verification Command**:
  ```bash
  cd ai-service && .venv\Scripts\python.exe -m pytest tests -v
  ```
