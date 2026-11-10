# Vertex Docs AI Microservice

A dedicated, high-performance document extraction, chunking, embedding, and Retrieval-Augmented Generation (RAG) microservice for the Vertex Docs Mobile platform.

---

## Capabilities

1. **Document Text & Markdown Extraction**:
   - Layout-aware structural markdown extraction via **PyMuPDF4LLM** and **PyMuPDF**.
   - Preserves 1-indexed page boundaries for citation accuracy.
   - Scanned and image-only document detection flagging `ocr_required`.

2. **Structural Semantic Chunking**:
   - Chunks text into 400–800 token units.
   - Extracts section headings (`# Heading`).
   - Injects provenance metadata (`<!-- page: X -->`) directly into each chunk.

3. **Embeddings & Vector Retrieval**:
   - Production embedding via OpenAI `text-embedding-3-small` (1536 dimensions).
   - Deterministic offline mock embedding provider for zero-cost, hermetic testing.
   - High-speed in-memory **NumPy cosine similarity** retrieval with similarity threshold filtering (`>= 0.25`).

4. **Grounded RAG Question Answering**:
   - Strict grounding system prompt preventing hallucinations.
   - Returns structured `Citation` objects with exact page numbers, snippets, and confidence scores.
   - Automatically cites `[Page X]` in textual answers.

5. **Tenant Isolation & Zero-Trust Security**:
   - Constant-time secret authentication via `X-Internal-Secret`.
   - Per-request tenant isolation via `X-User-Id`.
   - File size validation and safe temporary file cleanup.

---

## API Endpoints

### 1. `GET /health`
Returns service status, model configuration, and OpenAI connectivity.

### 2. `POST /ingest`
- **Headers**:
  - `X-Internal-Secret: <INTERNAL_SERVICE_SECRET>`
  - `X-User-Id: <USER_ID>`
- **Form Data**:
  - `document_id`: UUID
  - `file`: PDF file stream
- **Returns**: `IngestionResponse` with page count, OCR flag, and chunk list with 1536-dimensional embeddings.

### 3. `POST /rag/query`
- **Headers**:
  - `X-Internal-Secret: <INTERNAL_SERVICE_SECRET>`
  - `X-User-Id: <USER_ID>`
- **Body**:
  ```json
  {
    "conversation_id": "...",
    "document_id": "...",
    "question": "What are the key findings on page 2?",
    "chunks": [ ... ]
  }
  ```
- **Returns**: `RagQueryResponse` with grounded answer, page citations, model name, and token usage.

---

## Testing

Run all unit and integration tests:
```bash
python -m pytest tests
```
