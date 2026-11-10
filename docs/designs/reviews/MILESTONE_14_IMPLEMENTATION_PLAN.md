# Vertex Docs Mobile — Milestone 14: Production Scalability Implementation Plan

**Author / Architect:** Senior Cloud Architect & Lead AI Systems Engineer  
**Date:** November 7, 2026  
**Repository:** `Vertex-Docs-Mobile-App-Development`  
**Target Workload:** 1,000+ Registered Users | 50–100 Simultaneous Active Users | Global Android Reach  
**Review Type:** Implementation Plan & Technical Blueprint (Post-Milestone 13 Audit)  
**Status:** **APPROVED FOR EXECUTION — PLANNING COMPLETE**

---

## 1. Executive Summary

Milestone 13 conducted a comprehensive architectural audit of the Vertex Docs Mobile platform, identifying five critical bottlenecks that prevent reliable scaling to 50–100 simultaneous active users under real-world cloud conditions.

This document establishes the **dependency-ordered, production-ready implementation plan** to resolve all five bottlenecks systematically without destabilizing existing features:
1. **Direct-to-S3 Presigned Uploads:** Eliminate server-proxied file uploads and local container disk buffering, unblocking stateless multi-instance scaling and preventing V8 heap exhaustion.
2. **PostgreSQL Connection Pooling (Neon PgBouncer):** Reconfigure database connections to use transaction pooling on port 6543 with a dedicated migration channel, preventing connection pool exhaustion under concurrent spikes.
3. **Redis-Backed Rate Limiting:** Enforce token bucket rate limiting on authentication, AI chat, and heavy PDF operations using managed Redis.
4. **PostgreSQL `pgvector` Migration with Dual-Write Compatibility:** Transition similarity search to native in-database vector operations while preserving the existing `embedding_json` format for zero-downtime rollback.
5. **Private Production AI Hosting (Qwen2.5 & all-MiniLM):** Establish a secure, non-public hosting environment for the local AI models, defining realistic compute constraints, memory sizing, and latency expectations.

---

## 2. Architectural Dependency Graph & Phased Roadmap

To prevent circular dependencies and service disruptions, tasks are arranged in a strict dependency sequence:

```
  +-------------------------------------------------------------------------+
  | PHASE 1: INFRASTRUCTURE FOUNDATION & CONNECTION POOLING (PREREQUISITE)   |
  | - Task 2: Neon PgBouncer Connection Pooling (Zero Code, Config-Only)    |
  +------------------------------------+------------------------------------+
                                       |
                                       v
  +-------------------------------------------------------------------------+
  | PHASE 2: STORAGE STATELESSNESS & DIRECT-TO-S3 PIPELINE                  |
  | - Task 1: S3 Presigned Upload Tickets & Mobile Direct-to-Cloud Uploads  |
  +------------------------------------+------------------------------------+
                                       |
                                       v
  +-------------------------------------------------------------------------+
  | PHASE 3: TRAFFIC PROTECTION & ABUSE MITIGATION                          |
  | - Task 3: Redis Token Bucket Rate Limiting (Auth, AI, PDF Operations)   |
  +------------------------------------+------------------------------------+
                                       |
                                       v
  +-------------------------------------------------------------------------+
  | PHASE 4: HIGH-PERFORMANCE IN-DATABASE VECTOR RETRIEVAL                  |
  | - Task 4: PostgreSQL pgvector Migration with Dual-Write & JSON Fallback  |
  +------------------------------------+------------------------------------+
                                       |
                                       v
  +-------------------------------------------------------------------------+
  | PHASE 5: PRODUCTION PRIVATE AI COMPUTE & RUNTIME ISOLATION              |
  | - Task 5: Private AI Microservice & Model Hosting Strategy              |
  +-------------------------------------------------------------------------+
```

---

## 3. Task-by-Task Implementation Specifications

### Task 1: Direct-to-S3 Presigned File Uploads

#### 3.1 Existing Implementation Inspection
- **Current Flow:** In [`upload.middleware.ts`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/middlewares/upload.middleware.ts#L8-L23), Multer buffers 25 MB files to `./uploads/temp` on the Express host disk. In [`document.service.ts`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/services/document.service.ts#L149-L180), Node reads the file into memory buffer (`fs.promises.readFile`), computes SHA-256, and uploads to S3 via `PutObjectCommand`.
- **Failure Mode under 50–100 Users:** 20 concurrent 25 MB uploads require 500 MB disk buffering and 500 MB V8 heap memory. In multi-container setups, local disk is ephemeral and not shared, breaking multi-instance horizontal scaling.

#### 3.2 Target Architecture: Three-Way Handshake
Binary data travels directly from the mobile client to Amazon S3. Zero file bytes pass through the Node.js API Gateway.

```
Mobile App (Flutter)           Node.js API Gateway                Amazon S3 (ap-south-1)
      |                                |                                   |
      | 1. POST /upload-ticket         |                                   |
      |    (fileSize, mime, title)     |                                   |
      |------------------------------->|                                   |
      |                                | (Verify Quota & Auth)             |
      |                                | (Generate UUID storageKey)        |
      |                                | (Sign Presigned PUT URL, 5m exp)  |
      | 2. Ticket { uploadUrl, key }   |                                   |
      |<-------------------------------|                                   |
      |                                                                    |
      | 3. HTTP PUT binary payload directly to S3 (AES-256)                |
      |------------------------------------------------------------------->|
      |                                                                    |
      | 4. HTTP 200 OK (from S3 with ETag)                                 |
      |<-------------------------------------------------------------------|
      |                                |                                   |
      | 5. POST /confirm-upload        |                                   |
      |    { storageKey, checksum }    |                                   |
      |------------------------------->|                                   |
      |                                | (HeadObject: Verify Size & ETag)  |
      |                                | (Atomic DB Insert & Quota Update) |
      | 6. HTTP 201 Created            |                                   |
      |<-------------------------------|                                   |
```

#### 3.3 Implementation Plan
1. **S3 Service Extension ([`s3.service.ts`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/services/s3.service.ts)):**
   - Add `generatePresignedUploadUrl(userId: string, storageKey: string, ext: string, contentType: string, maxSizeBytes: number, expiresIn: number = 300): Promise<string>`.
   - Uses `@aws-sdk/s3-request-presigner` with `PutObjectCommand`.
   - Sets headers: `ServerSideEncryption: "AES256"`, `ContentType: contentType`.
2. **API Gateway Endpoints ([`document.routes.ts`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/routes/document.routes.ts) & [`document.controller.ts`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/controllers/document.controller.ts)):**
   - `POST /api/documents/upload-ticket`:
     - Validates payload: `{ fileName: string, fileSizeBytes: number, mimeType: string, title?: string }`.
     - Validates quota: `user.storageUsedBytes + BigInt(fileSizeBytes) <= user.storageQuotaBytes`.
     - Returns `{ uploadUrl: string, storageKey: string, expiresAt: string }`.
   - `POST /api/documents/confirm-upload`:
     - Validates payload: `{ storageKey: string, fileName: string, fileSizeBytes: number, title?: string, mimeType: string, checksumSha256?: string }`.
     - Calls S3 `HeadObjectCommand` to verify the file exists in S3 and its actual size matches reported size.
     - Performs atomic Prisma transaction: creates `Document` row and increments `User.storageUsedBytes`.
3. **Flutter Client Integration ([`document_api_service.dart`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/mobile/lib/features/documents/services/document_api_service.dart)):**
   - Update upload method to request upload ticket first.
   - Stream binary bytes from local file directly to S3 URL via `dio` / `http.put()` with progress tracking.
   - Send confirmation request to API Gateway upon 200 OK from S3.
   - **Local Vault Invariant:** Local Vault files remain strictly local on the device filesystem. Direct S3 upload is triggered **only** when the user explicitly taps "Upload to Cloud" or "Sync to Vault".
4. **Fallback & Rollback:**
   - Retain the existing `POST /api/documents/upload` route temporarily as a legacy fallback.
   - Rollback: Revert mobile client endpoint target to `/api/documents/upload`. Zero schema changes are required.

---

### Task 2: PostgreSQL Connection Pooling (Neon PgBouncer)

#### 3.4 Existing Implementation Inspection
- In [`environment.ts`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/config/environment.ts#L11), a single `DATABASE_URL` is parsed.
- In [`schema.prisma`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/prisma/schema.prisma#L7-L8), `url = env("DATABASE_URL")` connects directly to PostgreSQL port 5432.
- In [`prisma.ts`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/lib/prisma.ts), `PrismaClient` initializes with default pooling ($2 \times \text{CPUs} + 1$).
- **Failure Mode under 50–100 Users:** Free and starter PostgreSQL tiers (like Neon Free or AWS RDS t4g.micro) enforce strict direct connection limits (20–50 connections). When multiple backend containers or serverless tasks spawn, incoming requests exhaust connections, throwing `FATAL: remaining connection slots are reserved for non-replication superuser connections`.

#### 3.5 Target Dual-Channel Connection Architecture

```
                                +---------------------------------------------+
                                |             Node.js API Gateway             |
                                +----------------------+----------------------+
                                                       |
                                 DATABASE_URL (Port 6543, pgbouncer=true)
                                                       v
                                +---------------------------------------------+
                                |          Neon PgBouncer Pooler              |
                                |       (Transaction Pooling Mode)            |
                                |     Supports 100+ Pooled Client Conns       |
                                +----------------------+----------------------+
                                                       |
                                                       v
Prisma CLI Migrations --------->+---------------------------------------------+
(DIRECT_URL, Port 5432)         |          PostgreSQL Database Core           |
(Session-Level Advisory Locks)  |               (Port 5432)                   |
                                +---------------------------------------------+
```

#### 3.6 Implementation Plan
1. **Dual URL Configuration in `schema.prisma`:**
   ```prisma
   datasource db {
     provider  = "postgresql"
     url       = env("DATABASE_URL")      // Pooled URL (Port 6543)
     directUrl = env("DIRECT_URL")        // Non-pooled Direct URL (Port 5432)
   }
   ```
2. **Environment Variable Specifications (`backend/.env`):**
   - `DATABASE_URL`: `postgresql://user:pass@ep-xyz-pooler.ap-southeast-1.aws.neon.tech/vertex_docs?sslmode=require&pgbouncer=true&connection_limit=10`
   - `DIRECT_URL`: `postgresql://user:pass@ep-xyz.ap-southeast-1.aws.neon.tech/vertex_docs?sslmode=require`
3. **Prisma Client Tuning ([`prisma.ts`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/lib/prisma.ts)):**
   - Explicitly configure pool connection timeout (5,000 ms) and idle timeout (10,000 ms).
   - In transaction pooling mode, prepared statements are disabled by `?pgbouncer=true`, preventing `prepared statement "s0" already exists` errors across shared connections.
4. **Migration & Deployment Strategy:**
   - Production migrations (`prisma migrate deploy`) automatically utilize `directUrl` to establish session locks, while runtime queries route through the PgBouncer pooler.
5. **Rollback Plan:**
   - Remove `directUrl` from `schema.prisma` and point `DATABASE_URL` back to direct port 5432.

---

### Task 3: Redis-Backed Rate Limiting

#### 3.7 Existing Implementation Inspection
- No rate limiting middleware exists anywhere in the Express application.
- Authentication endpoints (`/api/auth/login`, `/api/auth/register`), heavy PDF tools (`/api/documents/merge`, `/api/documents/split`), and AI endpoints (`/api/ai/conversations/:id/messages`) can be called with unbounded frequency.
- **Failure Mode under 50–100 Users:** Malicious or runaway mobile clients can saturate CPU and memory by submitting dozens of concurrent PDF compressions or AI generation requests, locking out legitimate users.

#### 3.8 Target Rate Limiting Topology (Token Bucket via Redis)

```
+---------------------------------------------------------------------------------------------------+
| ROUTE RATE LIMITING SPECIFICATION                                                                |
+---------------------------------------------------------------------------------------------------+
| Tier / Endpoint Pattern       | Max Requests | Time Window | Key Identifier       | Burst Capacity|
+-------------------------------+--------------+-------------+----------------------+---------------+
| Unauthenticated Auth Routes   | 10 requests  | 60 seconds  | Client IP (req.ip)   | 15 requests   |
| (/api/auth/login, register)   |              |             |                      |               |
| Standard API Routes           | 60 requests  | 60 seconds  | User ID (JWT `sub`)  | 100 requests  |
| (/api/documents list/get)     |              |             |                      |               |
| Heavy PDF Operation Tools     | 10 operations| 60 seconds  | User ID (JWT `sub`)  | 15 operations |
| (/api/documents/merge, split) |              |             |                      |               |
| AI Assistant Chat / RAG       | 10 queries   | 60 seconds  | User ID (JWT `sub`)  | 12 queries    |
| (/api/ai/conversations/*/msg) |              |             |                      |               |
+-------------------------------+--------------+-------------+----------------------+---------------+
```

#### 3.9 Implementation Plan
1. **Redis Client Infrastructure ([`backend/src/lib/redis.ts`]):**
   - Configure a resilient Redis client supporting both standard Redis TCP (`ioredis`) and HTTP REST (`@upstash/redis` for serverless/edge compatibility).
   - Environment variables: `REDIS_URL` or `UPSTASH_REDIS_REST_URL` + `UPSTASH_REDIS_REST_TOKEN`.
   - **Fail-Open Design:** If Redis suffers an outage, the rate limiter logs a warning and allows the request to pass through rather than returning HTTP 500 errors.
2. **Rate Limit Middleware ([`backend/src/middlewares/rate-limit.middleware.ts`]):**
   - Implement a sliding window counter via Redis Lua script:
     ```lua
     local key = KEYS[1]
     local limit = tonumber(ARGV[1])
     local current = redis.call('INCR', key)
     if current == 1 then
         redis.call('EXPIRE', key, ARGV[2])
     end
     if current > limit then
         return 0
     else
         return 1
     end
     ```
   - On limit breach: Returns `HTTP 429 Too Many Requests` with response headers:
     - `Retry-After: <seconds>`
     - `X-RateLimit-Limit: <max>`
     - `X-RateLimit-Remaining: 0`
     - JSON body: `{ error: "RateLimitExceeded", code: "RATE_LIMIT_EXCEEDED", message: "Too many requests. Please retry in X seconds.", retryAfterSeconds: X }`.
3. **Route Attachment ([`app.ts`], [`auth.routes.ts`], [`document.routes.ts`], [`ai.routes.ts`]):**
   - Attach IP limiter globally to auth router.
   - Attach User limiter to PDF tool endpoints and AI chat endpoints.
4. **Rollback Plan:**
   - Set environment variable `RATE_LIMIT_ENABLED=false` to bypass the middleware without redeploying code.

---

### Task 4: PostgreSQL `pgvector` Migration Strategy

#### 3.10 Existing Implementation Inspection
- Schema in [`schema.prisma`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/prisma/schema.prisma#L167):
  ```prisma
  model DocumentChunk {
    ...
    embeddingJson  String?   @db.Text @map("embedding_json") // Development fallback
    embeddingModel String?   @map("embedding_model")
  }
  ```
- Retrieval in [`ai.service.ts`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/src/services/ai.service.ts#L310) & [`retrieval.py`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/ai-service/app/services/retrieval.py#L73-L100): Node fetches all chunks for a document from PostgreSQL, constructs a large JSON array, and sends it to FastAPI `/rag/query`. Python parses the stringified floats and calculates cosine similarity in a linear loop.
- **Failure Mode under 50–100 Users:** For a 100-page document (300 chunks), each chat question transmits 2.5 MB of JSON internally. 10 concurrent questions transfer 25 MB/sec, causing severe memory allocation spikes in Node and Python.

#### 3.11 Dual-Write & Zero-Downtime Migration Architecture

```
Step 1: Raw SQL Migration
   - Enable pgvector: CREATE EXTENSION IF NOT EXISTS vector;
   - Add column: ALTER TABLE document_chunks ADD COLUMN embedding vector(384);
   - Add HNSW Index: CREATE INDEX document_chunks_embedding_hnsw_idx 
                     ON document_chunks USING hnsw (embedding vector_cosine_ops);

Step 2: Dual-Write Ingestion (FastAPI & Node)
   - When new document is ingested:
     Write BOTH embedding_json (TEXT) AND embedding (vector(384))
   - Guarantees 100% backward compatibility with existing retrieval code.

Step 3: Background Backfill Script
   - Run background worker to backfill existing records:
     UPDATE document_chunks 
     SET embedding = embedding_json::vector 
     WHERE embedding_model = 'all-minilm' 
       AND embedding_json IS NOT NULL 
       AND embedding IS NULL;

Step 4: Native In-Database Vector Retrieval
   - Replace Node->Python chunk JSON transmission with direct SQL query:
     SELECT id, chunk_index, page_number, heading, content, embedding_model,
            1 - (embedding <=> $1::vector) AS similarity
     FROM document_chunks
     WHERE document_id = $2
       AND embedding IS NOT NULL
     ORDER BY embedding <=> $1::vector ASC
     LIMIT $3;
   - Returns ONLY the top 5 chunks (2 KB) directly to Node.js!
```

#### 3.12 Dimension Compatibility Specification
- The active local model `all-minilm` strictly generates **384-dimensional** unit vectors.
- If the system is toggled to OpenAI (`text-embedding-3-small`), vectors are **1536-dimensional**.
- **Vector Space Invariant:** In PostgreSQL, a `vector(384)` column cannot accept 1536 dimensions.
  - To support seamless switching without schema alterations:
    - Add `embedding_384 vector(384)` for Ollama / MiniLM.
    - Add `embedding_1536 vector(1536)` for OpenAI.
    - Or maintain active column `embedding vector(384)` and fall back to `embedding_json` when running OpenAI.
- **Rollback Plan:**
  - If `pgvector` extension is unavailable or causes issues, simply execute:
    `DROP INDEX IF EXISTS document_chunks_embedding_hnsw_idx;`
    `ALTER TABLE document_chunks DROP COLUMN IF EXISTS embedding;`
  - The codebase immediately continues using the verified `embedding_json` fallback path without data loss.

---

### Task 5: Production AI Hosting Strategy (Qwen2.5 & all-MiniLM)

#### 3.13 Realistic Compute, Memory & Latency Profile
Neither provider marketing claims nor hypothetical free-tier specs are assumed. Calculations are grounded in physical model parameters:

```
+---------------------------------------------------------------------------------------------------+
| REALISTIC MODEL RUNTIME SPECIFICATIONS                                                            |
+---------------------------------------------------------------------------------------------------+
| Metric                            | Embedding: all-minilm         | Chat LLM: qwen2.5:1.5b        |
+-----------------------------------+-------------------------------+-------------------------------+
| Parameter Count                   | 22.7 Million                  | 1.54 Billion                  |
| Quantization / Precision          | FP16 (Dense)                  | Q4_K_M (4-bit Medium)         |
| Disk / Download Size              | 45 MB                         | 986 MB                        |
| Base Weight RAM / VRAM Footprint  | 120 MB                        | 1,420 MB                      |
| Context Working Memory (KV Cache) | Negligible (< 10 MB)          | ~350 MB per 2,048 tokens      |
| Working RAM for 1 Active Request  | ~150 MB                       | ~1,800 MB (1.8 GB)            |
| Working RAM for 4 Concurrent Convs| ~200 MB                       | ~2,850 MB (2.85 GB)           |
| CPU Inference Latency (4 vCPU)    | 15 ms / chunk                 | 15 – 22 tokens/s (8–12s query)|
| GPU Inference Latency (T4 / L4)   | 2 ms / chunk                  | 85 – 120 tokens/s (2–3s query)|
+---------------------------------------------------------------------------------------------------+
```

#### 3.14 Evaluation of Hosting Environments

```
+---------------------------------------------------------------------------------------------------+
| HOSTING TIERS EVALUATION                                                                          |
+---------------------------------------------------------------------------------------------------+
| Platform / Tier       | Resource Limits        | Estimated Cost / Mo   | Suitability Assessment   |
+-----------------------+------------------------+-----------------------+--------------------------+
| Render Free Tier      | 512 MB RAM, 0.1 vCPU   | ₹0 ($0.00)            | NOT VIABLE (Immediate OOM|
|                       |                        |                       | crash; needs > 2GB RAM)  |
| Self-Hosted Windows   | Host RAM & GPU         | ₹0 (Existing hardware)| VIABLE FOR STAGING / DEV |
| (Cloudflare Tunnel)   | (Your local machine)   |                       | (Requires host powered on|
| Hugging Face Spaces   | 2 vCPU, 16 GB RAM      | ₹0 (Community Tier;   | VIABLE FOR DEV / BETA    |
| (Docker Space)        | (No GPU, Shared CPU)   | Subject to sleep)     | (Cold starts, CPU speed) |
| Cloud CPU Container   | 2 vCPU, 4 GB RAM       | ₹1,000 – ₹1,500       | VIABLE FOR LOW CONCURR.  |
| (Render / DO Droplet) | (Guaranteed memory)    | ($12 – $18 / month)   | (High latency under load)|
| Serverless Cloud GPU  | 1x Nvidia T4 (16GB)    | ₹500 – ₹1,200         | HIGHLY RECOMMENDED FOR   |
| (RunPod / Modal.com)  | (Pay-per-second, $0.20)| (Based on usage)      | PRODUCTION SCALE         |
| Managed Cloud API     | Serverless API         | ₹400 – ₹1,000         | ZERO-MAINTENANCE PROD    |
| (Groq / OpenAI)       | (High throughput)      | ($5 – $12 / month)    | (Zero infra management)  |
+---------------------------------------------------------------------------------------------------+
```

#### 3.15 Production AI Network Security Architecture
Under no circumstances may the Ollama daemon or the FastAPI microservice be exposed to the public internet:

```
                            +-----------------------------------------------+
                            |             PUBLIC INTERNET (TLS)             |
                            +-----------------------+-----------------------+
                                                    |
                                                    v
                            +-----------------------------------------------+
                            |              Node.js API Gateway              |
                            |       - JWT Authentication & RBAC             |
                            |       - Token Bucket Rate Limiting            |
                            |       - User Document Ownership Checks        |
                            +-----------------------+-----------------------+
                                                    |
                     PRIVATE SUBNET / DOCKER NETWORK (Zero Public IP)
                                                    |
                     Internal HMAC Secret Header: X-Internal-Secret
                     Tenant Context Header:       X-User-Id
                                                    |
                                                    v
                            +-----------------------------------------------+
                            |          FastAPI AI Microservice              |
                            |            (Port 8000, Private)               |
                            |  - verify_internal_secret (constant time)     |
                            |  - Strict system prompt grounding             |
                            +-----------------------+-----------------------+
                                                    |
                                   Loopback: 127.0.0.1:11434 (Strict)
                                                    |
                                                    v
                            +-----------------------------------------------+
                            |             Ollama AI Engine                  |
                            |            (qwen2.5:1.5b + all-minilm)        |
                            +-----------------------------------------------+
```

1. **Private Binding:** Ollama binds exclusively to loopback `127.0.0.1:11434`.
2. **Gateway-Only Ingress:** The FastAPI AI microservice accepts connections solely from the Node.js API Gateway private IP address.
3. **Cryptographic Validation:** Every incoming request to FastAPI requires `X-Internal-Secret` verified via `secrets.compare_digest` and `X-User-Id` for strict tenant context propagation.
4. **FastAPI Hardening:** In production, remove wildcard CORS (`allow_origins=["*"]`) from [`main.py`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/ai-service/app/main.py#L18) and disable Swagger docs (`docs_url=None`, `redoc_url=None`).

---

## 4. Financial Plan & Cost Estimates (in INR & USD)

*Note: All INR calculations are based on an estimated benchmark exchange rate of **$1.00 USD $\approx$ ₹84.00 INR**. Real billing may fluctuate based on prevailing currency exchange rates and cloud provider taxes.*

### 4.1 Plan A: Zero-Cost Development / Beta Tier (₹0 / Month)

```
+---------------------------------------------------------------------------------------------------+
| PLAN A: ZERO-COST OPERATING BUDGET                                                                |
+---------------------------------------------------------------------------------------------------+
| Component             | Selected Service & Plan         | Cost (USD) | Cost (INR) | Limitations   |
+-----------------------+---------------------------------+------------+------------+---------------+
| API Gateway           | Render Web Service (Free)       | $0.00      | ₹0         | Cold starts   |
| Database              | Neon Serverless PostgreSQL (Free| $0.00      | ₹0         | 0.5 GB storage|
| Storage               | AWS S3 (Free Tier 12-Month)     | $0.00      | ₹0         | 5 GB limit    |
| Redis Cache & Queue   | Upstash Redis (Free Tier)       | $0.00      | ₹0         | 10k cmds/day  |
| AI Compute Engine     | Self-Hosted Host via Cloudflare | $0.00      | ₹0         | Host must be  |
|                       | Tunnel OR Hugging Face Space    |            |            | powered on    |
+-----------------------+---------------------------------+------------+------------+---------------+
| TOTAL MONTHLY EXPENSE |                                 | $0.00      | ₹0.00      | Staging Only  |
+---------------------------------------------------------------------------------------------------+
```

---

### 4.2 Plan B: Scalable Production Tier (50–100 Concurrent Users)

```
+---------------------------------------------------------------------------------------------------+
| PLAN B: PRODUCTION OPERATING BUDGET (1,000+ USERS, 50–100 CONCURRENT)                            |
+---------------------------------------------------------------------------------------------------+
| Component             | Selected Service & Specification| Cost (USD) | Estimated Cost (INR)       |
+-----------------------+---------------------------------+------------+----------------------------+
| API Gateway (Node.js) | Render Starter or AWS ECS Fargate| $14 – $25  | ₹1,175 – ₹2,100 / month    |
|                       | (2 instances, autoscaled)       |            |                            |
| Database (PostgreSQL) | Neon Launch Tier (PgBouncer,    | $19.00     | ₹1,596 / month             |
|                       | 10 GB storage, PITR backups)    |            |                            |
| Cloud Object Storage  | AWS S3 Standard (ap-south-1)    | $5 – $10   | ₹420 – ₹840 / month        |
|                       | (50 GB storage + egress bandw.) |            |                            |
| Redis Queue & Cache   | Upstash Redis Pro or Managed    | $10.00     | ₹840 / month               |
|                       | Redis (High-throughput persistence)|         |                            |
| Dedicated AI Compute  | RunPod Serverless GPU (Nvidia T4| $15 – $30  | ₹1,260 – ₹2,520 / month    |
|                       | pay-per-second inference)       |            |                            |
| Domain & Cloudflare   | Cloudflare Pro (WAF + DDoS prot)| $0 – $20   | ₹0 – ₹1,680 / month        |
+-----------------------+---------------------------------+------------+----------------------------+
| TOTAL ESTIMATED BUDGET|                                 | $63 – $114 | ₹5,290 – ₹9,576 / month    |
+---------------------------------------------------------------------------------------------------+
```

---

## 5. Security & Isolation Preservation Matrix

```
+---------------------------------------------------------------------------------------------------+
| SECURITY & ISOLATION PRESERVATION CHECKLIST                                                       |
+---------------------------------------------------------------------------------------------------+
| Security Domain       | Current Mechanism                   | Preserved Architecture Invariant    |
+-----------------------+-------------------------------------+-------------------------------------+
| Authentication        | 15m HMAC-SHA256 JWTs                | Preserved; unauthenticated requests |
|                       |                                     | rejected with HTTP 401.             |
| Tenant Isolation      | S3 key partitioning:                | Preserved; presigned upload tickets |
|                       | documents/{userId}/{storageKey}.pdf | strictly enforce userId directory.  |
| Local Vault Privacy   | Android Scoped Storage on-device    | Preserved; Local Vault files NEVER  |
|                       |                                     | touch S3 without explicit user tap. |
| AI Microservice Auth  | X-Internal-Secret constant-time cmp | Preserved; Ollama completely hidden |
|                       |                                     | behind private internal network.    |
| Document Ownership    | SELECT ... WHERE id=docId AND       | Preserved; cross-tenant access      |
|                       | userId=user.id                      | returns HTTP 404 (anti-enumeration).|
+---------------------------------------------------------------------------------------------------+
```

---

## 6. Verification & Testing Strategy

Each task must pass rigorous automated and manual test suites before promotion:

```
+---------------------------------------------------------------------------------------------------+
| TEST SUITE BY IMPLEMENTATION TASK                                                                 |
+---------------------------------------------------------------------------------------------------+
| Task                  | Test Verification Procedure         | Pass / Acceptance Criteria          |
+-----------------------+-------------------------------------+-------------------------------------+
| Task 1: Direct-to-S3  | 1. Request ticket for 20 MB PDF.    | Ticket returned with signed S3 URL; |
| Uploads               | 2. Upload binary directly to S3.    | S3 returns 200; confirmation inserts|
|                       | 3. Confirm upload with gateway.     | DB row; quota increments accurately.|
|                       | 4. Attempt forged ticket / bad size.| Quota breach returns HTTP 413.      |
| Task 2: Neon PgBouncer| 1. Spin up 50 concurrent Prisma     | 0 connection timeout errors;        |
| Pooling               |    queries via tsx test runner.     | Active connections stay <= 10;      |
|                       | 2. Run prisma migrate deploy.       | Migration cleanly succeeds via direct|
| Task 3: Redis Rate    | 1. Fire 15 login requests in 10s.   | Requests 1-10 succeed; requests     |
| Limiting              | 2. Fire 15 AI chat queries in 10s.  | 11-15 return HTTP 429 + Retry-After;|
|                       | 3. Terminate Redis service.         | System fails open gracefully.       |
| Task 4: pgvector      | 1. Execute vector migration SQL.    | pgvector extension active;          |
| Migration             | 2. Ingest 5-page PDF document.      | Top 5 chunks returned in < 20ms;    |
|                       | 3. Execute similarity query via SQL.| Similarity matches NumPy baseline.  |
| Task 5: AI Private    | 1. Send 5 concurrent RAG queries.   | All 5 respond with citations;       |
| Hosting               | 2. Attempt public HTTP probe to     | Ollama port unreachable externally; |
|                       |    Ollama port 11434.               | Response latency within SLO budget. |
+---------------------------------------------------------------------------------------------------+
```

---

## 7. Recommended Implementation Sequence & Starting Task

### Implementation Order:
1. **Milestone 14.1 — Task 2: PostgreSQL Connection Pooling (Neon PgBouncer)**
   - *Rationale:* Zero risk, configuration-only change that immediately protects the database from connection exhaustion during subsequent testing.
2. **Milestone 14.2 — Task 1: Direct-to-S3 Presigned File Uploads**
   - *Rationale:* Removes the largest server memory and network bottleneck, making backend instances truly stateless.
3. **Milestone 14.3 — Task 3: Redis-Backed Rate Limiting**
   - *Rationale:* Protects all endpoints from abuse and traffic spikes before scaling up user tests.
4. **Milestone 14.4 — Task 4: PostgreSQL `pgvector` Migration**
   - *Rationale:* Optimizes similarity search from $O(N)$ multi-megabyte JSON thrashing down to $O(\log N)$ in-database SQL lookups.
5. **Milestone 14.5 — Task 5: Production AI Hosting Deployment**
   - *Rationale:* Deploys the isolated AI microservice and models to production-ready compute.

---

### External Services & Accounts Required

```
+---------------------------------------------------------------------------------------------------+
| EXTERNAL ACCOUNTS REQUIRED                                                                        |
+---------------------------------------------------------------------------------------------------+
| Service               | Purpose                             | Pricing Tier to Open / Use          |
+-----------------------+-------------------------------------+-------------------------------------+
| Neon.tech             | Serverless PostgreSQL with PgBouncer| Free Tier (Dev) / Launch ($19/mo)   |
| Amazon Web Services   | S3 Cloud Storage (ap-south-1 Mumbai)| Free Tier (12 months) / Standard S3 |
| Upstash.com           | Serverless Redis (Rate Limiting)    | Free Tier (10k cmds/day) / Pay-as-go|
| RunPod.io / Modal.com | Serverless GPU for Qwen2.5 / Ollama | Pay-per-second GPU ($0.20/hr active)|
| Cloudflare            | DNS, DDoS Protection, SSL/TLS Edge  | Free Plan                           |
+---------------------------------------------------------------------------------------------------+
```

---

### First Implementation Task to Begin

> [!IMPORTANT]
> **IMMEDIATE NEXT ACTION:**  
> Begin **Milestone 14.1: Task 2 — PostgreSQL Connection Pooling Configuration**.  
> This requires updating [`schema.prisma`](file:///C:/Users/aswin/AndroidStudioProjects/Vertex-Docs-Mobile-App-Development/backend/prisma/schema.prisma) with `directUrl`, updating `backend/.env.example`, and tuning Prisma connection limits without touching application business logic.
