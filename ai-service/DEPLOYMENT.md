# Vertex Docs AI Microservice — Deployment Guide

This guide details the deployment options for the Vertex Docs Python FastAPI AI microservice (`ai-service`).

---

## 1. Architecture Overview

The Vertex Docs AI microservice is an **internal** service that should never be exposed directly to the public internet without an API Gateway.

```
[Flutter Mobile App]
        │  (JWT Authenticated)
        ▼
[Node.js Express Gateway] (Port 5000)
        │
        ├── PostgreSQL 18 (Metadata, Conversations, Document Chunks)
        └── (Internal Secret + Tenant X-User-Id Header)
        ▼
[FastAPI AI Microservice] (Port 8000)
        ├── PyMuPDF4LLM Extraction
        ├── Structural Chunking & Heading Detection
        ├── Vector Embeddings (text-embedding-3-small)
        └── Grounded RAG Query Engine (gpt-4o-mini / Mock Fallback)
```

---

## 2. Environment Variables

| Variable | Description | Default | Required in Production |
|---|---|---|---|
| `PORT` | Listening port | `8000` | Yes (injected by host) |
| `HOST` | Bind address | `0.0.0.0` (Docker) / `127.0.0.1` | Yes |
| `INTERNAL_SERVICE_SECRET` | Shared secret with Node.js gateway | Must be configured | **Yes (Keep Secret)** |
| `OPENAI_API_KEY` | OpenAI API key for embeddings and RAG | None (Mock active if omitted) | Yes |
| `EMBEDDING_MODEL` | Embedding model identifier | `text-embedding-3-small` | No |
| `CHAT_MODEL` | Chat completion model identifier | `gpt-4o-mini` | No |
| `MAX_FILE_SIZE_BYTES` | Maximum ingestion payload in bytes | `26214400` (25 MB) | No |

---

## 3. Local Development Setup

### Prerequisites
- Python 3.12+ (or 3.14)
- Virtual environment

```bash
cd ai-service
python -m venv .venv

# On Windows
.\.venv\Scripts\Activate.ps1

# On Linux/macOS
source .venv/bin/activate

pip install -r requirements.txt
```

### Running the Microservice
```bash
python -m uvicorn app.main:app --host 127.0.0.1 --port 8000 --reload
```

### Running Test Suite
```bash
python -m pytest tests
```

---

## 4. Production Deployment

### Option A: Render (Private Service / Web Service)
1. In the Render Dashboard, create a **New Web Service** or **Private Service**.
2. Connect repository `Vertex-Docs-Mobile-App-Development`.
3. Root Directory: `ai-service`.
4. Environment: `Docker` (or `Python 3`).
5. Set Environment Variables:
   - `INTERNAL_SERVICE_SECRET`: Strong random string matching the Node.js backend.
   - `OPENAI_API_KEY`: Your OpenAI API Key.
   - `EMBEDDING_MODEL`: `text-embedding-3-small`.
   - `CHAT_MODEL`: `gpt-4o-mini`.
6. Health Check Path: `/health`.

### Option B: Docker Container
Build and run the containerized service:

```bash
docker build -t vertex-docs-ai-service .
docker run -d \
  -p 8000:8000 \
  -e INTERNAL_SERVICE_SECRET="your-production-secret" \
  -e OPENAI_API_KEY="sk-..." \
  --name vertex-ai \
  vertex-docs-ai-service
```

---

## 5. Security Checklist
- [x] Internal service secret authentication via constant-time comparison.
- [x] Strict tenant isolation using `X-User-Id` header validated by API Gateway.
- [x] Temporary files safely unlinked in `finally` blocks.
- [x] Grounding prompt prevents hallucination and prompt injection.
- [x] In-memory cosine similarity retrieval avoids untrusted external execution.
- [x] Non-root user in Docker container (`appuser`).
