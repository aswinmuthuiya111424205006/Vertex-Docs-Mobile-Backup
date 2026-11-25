# JM Vertex Docs Mobile — System Architecture

**JM Vertex Docs Mobile** is an enterprise-grade document management and AI assistant platform. It brings together local-first offline processing, secure private cloud storage (AWS S3), a 74-tool document transformation engine, and on-device / local-hardware AI inference (Ollama with Qwen 2.5 / Qwen3).

---

## 1. High-Level System Architecture

```mermaid
graph TD
    User([User Device]) -->|Material 3 UI / Voice / Gestures| Client[Flutter Mobile App<br/>lib/ in mobile/]

    subgraph MobileClient["Flutter Client Architecture"]
        Client --> AIAgent["JM Vertex Docs AI Assistant<br/>Dashboard / Chat / 74 Tools"]
        Client --> LocalEngines["On-Device Processing Engines<br/>PDF Merge / Convert / Compress / OCR"]
        Client --> ClientStorage["Local Vault & Secure Storage<br/>flutter_secure_storage / sqflite"]
    end

    subgraph APITier["Backend API Gateway (Express 5 + TypeScript)"]
        Client -->|HTTPS / REST| Gateway["Express 5 REST API Gateway<br/>(Render Production & Local Port 5000)"]
        Gateway --> AuthMW["JWT Auth & Ownership Middleware"]
        Gateway --> DocService["Document Service"]
        Gateway --> S3Service["AWS S3 Storage Service<br/>@aws-sdk/client-s3"]
        Gateway --> AIService["AI & Ollama Proxy Service"]
    end

    subgraph DataStorage["Persistence & Cloud Storage"]
        DocService --> PrismaORM["Prisma ORM 6.4+"]
        PrismaORM --> Postgres[(PostgreSQL 18 Database<br/>Neon / Managed PostgreSQL)]
        S3Service --> S3Bucket[("Amazon S3 Bucket<br/>(Private, ap-south-1 Mumbai)<br/>Presigned URLs")]
        DocService --> LocalFallback[("Local Storage Fallback<br/>uploads/")]
    end

    subgraph AIInfrastructure["AI Inference Tier"]
        AIService --> OllamaInstance["Ollama LLM Instance<br/>Qwen 2.5 1.5B / Qwen3 1.7B<br/>(Port 11434)"]
        AIService --> CloudAIFallback["OpenAI Fallback Service<br/>gpt-4o-mini & Embeddings"]
    end
```

---

## 2. Decoupled Monorepo Structure

The project is organized as a unified monorepo:

| Directory | Subsystem | Core Technologies | Primary Role |
| :--- | :--- | :--- | :--- |
| `mobile/` | Flutter Mobile Client | Flutter 3.47+, Dart 3.13+, Material 3 | Android application with JM Vertex Docs branding, exact 3-screen AI Agent UI, 74 document tools, and client-side processing |
| `backend/` | REST API Gateway | Node.js 20+, TypeScript 5, Express 5, Prisma 6 | User authentication, document metadata, dual-vault management, S3 storage integration, and AI proxying |
| `ai-service/` | FastAPI AI Microservice | Python 3.11+, FastAPI, PyMuPDF, LangChain | Specialized layout extraction, semantic document chunking, and vector embedding pipelines |
| `docs/` | System Documentation | Markdown, Architecture Specs, Diagrams | Specifications, setup guides, API specs, and security policies |

---

## 3. Storage Architecture: Dual-Vault & AWS S3 Integration

Vertex Docs implements a dual-vault document isolation pattern:

1. **Local Vault (Tier 1 - Offline First)**:
   - Encrypted device-local storage using application sandbox directories.
   - Files are stored privately and accessible completely offline without network connectivity.
   - In backend development mode without cloud credentials, documents fall back cleanly to `uploads/`.

2. **Cloud Vault (Tier 2 - AWS S3 Private Storage)**:
   - Hosted in AWS region `ap-south-1` (Mumbai).
   - Utilizes `@aws-sdk/client-s3` and `@aws-sdk/s3-request-presigner`.
   - **Strictly Private Bucket**: Public bucket access is completely blocked (`BlockPublicAcls`, `BlockPublicPolicy`, `IgnorePublicAcls`, `RestrictPublicBuckets`).
   - **Upload Flow**: Binary uploads are streamed through authenticated endpoints (`POST /api/documents/upload`), validated for file size, MIME type, and user quota.
   - **Download Flow**: Direct object URLs are never made public. Access generates time-limited presigned GET URLs (default 15 minutes) or streams securely via `GET /api/documents/:id/download`.
   - **Ownership Isolation**: Every document is bound to a `userId` in PostgreSQL. Requests verify ownership before generating signed URLs or executing delete actions.

---

## 4. JM Vertex Docs AI Agent Architecture

The AI subsystem incorporates a production-ready conversational assistant with comprehensive tool orchestration:

```mermaid
sequenceDiagram
    autonumber
    actor User as User (Flutter Mobile)
    participant UI as AI Chat Screen
    participant Orch as AiToolOrchestrator
    participant Backend as Express Backend (/api/ai)
    participant Ollama as Local Ollama (Qwen)
    participant S3 as AWS S3 Storage

    User->>UI: "Compress this contract and extract the names"
    UI->>Orch: Parse intent & parameters
    Orch->>UI: Show tool execution step: "Compressing PDF"
    Orch->>Backend: Execute compression job
    Backend->>S3: Read / write compressed document
    Backend-->>Orch: Job completed (size reduced 48%)
    Orch->>UI: Update step status to 'Completed'
    UI->>Backend: POST /api/ai/chat (with context & tool result)
    Backend->>Ollama: Prompt with system instructions & Qwen model
    Ollama-->>Backend: Synthesized response with extracted entities
    Backend-->>UI: Streamed / completed chat response
    UI-->>User: Render styled message bubble & artifact chips
```

### Key AI Components:
- **`AiAgentHeader`**: Compact branded top bar with logo, title, hamburger navigation, and quick notification counter.
- **`AiHeroCard`**: Compact gradient hero banner with intelligent assistant subtitle and friendly robot illustration.
- **Quick-Access Tools Grid**: 6 prominent cards (Convert PDF, Merge PDFs, Compress PDF, OCR & Extract, Translate, Summary & Insights).
- **All 74 Tools Matrix**: Expandable bottom sheet and catalog exposing the full 74-tool processing suite organized across 6 functional categories.
- **`ChatBubble` with Honest Progress**: Chat message bubble with resilient layout, auto-scrolling, indeterminate progress indicator when step percentages are unmeasured, and clean error recovery.
- **`OllamaApiService` & Backend Gateway**: Connects the mobile client to the backend proxy or direct Ollama instance on port 11434 with health detection and model discovery.

---

## 5. Security & Authentication Model

- **Dual-Token System**:
  - Access Token: Short-lived (15 minutes), signed with `JWT_SECRET`.
  - Refresh Token: Long-lived (7 days), cryptographically hashed in PostgreSQL with single-session revocation.
- **Password Hardening**: Salted bcrypt hashing with 12 salt rounds.
- **IDOR Protection**: Insecure Direct Object References are prevented by enforcing `WHERE id = :documentId AND userId = :currentUserId` across all Prisma queries.
- **Credential Segregation**: Zero hardcoded credentials. Secret resolution uses OS environment variables or secure production secret managers (Render Secrets, AWS Secrets Manager).
