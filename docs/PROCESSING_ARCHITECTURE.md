# VERTEX DOCS — HYBRID PROCESSING ARCHITECTURE SPECIFICATION
**Document ID:** VTX-ARCH-2026-001  
**Version:** 1.0.0-PROD  
**Status:** Approved Architecture Baseline  
**Authors:** Principal Software Architect, Senior Flutter Engineer, Senior Backend Engineer  

---

## 1. Executive Summary & Architectural Vision

Vertex Docs Mobile is an enterprise-grade document engineering platform providing 72 discrete PDF, document conversion, editing, optical character recognition (OCR), and machine-learning intelligence capabilities. To deliver sub-second processing speeds, uncompromised document privacy, zero cloud subscription lock-in for core utilities, and high-fidelity rendering for complex document transformations, Vertex Docs implements a **Tiered Hybrid Processing Architecture**.

The system dynamically balances execution between three computational tiers:
1. **Tier 1 (Client-Side Local Sandbox):** Native Flutter Dart execution running on the mobile device (utilizing optimized isolates, SIMD vector rendering, and Google ML Kit on-device neural runtimes).
2. **Tier 2 (Node.js High-Throughput Processing Core):** Express/TypeScript backend managing stream manipulation, lossless PDF cross-reference repair, OpenXML binary synthesis, vault synchronization, and cryptographic signature workflows.
3. **Tier 3 (Python ML Layout & Vision Engine):** FastAPI asynchronous service running high-capacity optical character recognition, vision-based layout segmentation (YOLO/LayoutLMv3/Surya), and tabular graph extraction.

```mermaid
flowchart TD
    subgraph Client ["Client Tier (Flutter Mobile App)"]
        UI[User / UI Layer]
        Router{Hybrid Processing Router}
        LocalEngine[Local PDF / ML Kit Engine]
        Vault[Encrypted Local Vault]
    end

    subgraph Edge ["Network & Security Boundary"]
        TokenAuth[JWT / Biometric Key Verification]
        TLS[TLS 1.3 End-to-End Encryption]
    end

    subgraph Backend ["Backend Core Tier (Node.js / Express / TypeScript)"]
        API[API Gateway / Ingestion Controller]
        S3Storage[Private Object Storage / S3 / Encrypted Disk]
        DB[(PostgreSQL / Prisma ORM)]
        DocxGen[OpenXML Binary Synthesizer]
        PdfStreamEngine[PDF Stream & Repair Engine]
    end

    subgraph MLTier ["ML Vision Tier (Python FastAPI Service)"]
        MLRouter[Async ML Dispatcher]
        SuryaOCR[Paddle / Surya Vision OCR]
        LayoutEngine[Geometric Layout Analyzer]
        TableExtractor[Tabular Lattice & Graph Extractor]
    end

    UI --> Router
    Router -->|Local Capability & Constraints Met| LocalEngine
    LocalEngine --> Vault
    Router -->|High Complexity / Offline Ineligible| TokenAuth
    TokenAuth --> TLS --> API
    API --> DB
    API --> S3Storage
    API --> DocxGen
    API --> PdfStreamEngine
    API -->|Layout Analysis / OCR Request| MLRouter
    MLRouter --> SuryaOCR
    MLRouter --> LayoutEngine
    MLRouter --> TableExtractor
    MLRouter -->|Document IR JSON| API
    API -->|High-Fidelity Document| UI
```

---

## 2. Hybrid Processing Decision Engine

The Hybrid Processing Router evaluates incoming jobs deterministically before allocating execution resources. Every operation is subjected to a parametric policy evaluation considering seven variables:
1. **Document File Size ($S$):** Raw byte length.
2. **Page Count ($P$):** Total discrete pages in document tree.
3. **Device Resource Envelope ($R_{dev}$):** Available RAM, battery state, thermal throttling state.
4. **Network Connectivity ($N$):** Bandwidth, latency, metering status (cellular vs Wi-Fi).
5. **Operation Complexity Class ($C_{op}$):** Algorithmic complexity ($O(1)$ metadata edit vs $O(N \cdot M)$ vision segmentation).
6. **Data Privacy Classification ($L_{priv}$):** Zero-knowledge local vault vs standard enterprise synced storage.
7. **ML Model Dependency ($M_{req}$):** Whether execution demands deep neural weights exceeding mobile storage constraints.

### 2.1 Formal Decision Matrix

| Capability Category | Operations | Local Execution Criteria | Backend Offload Criteria | Python ML Offload Criteria |
| :--- | :--- | :--- | :--- | :--- |
| **Basic Stream Utilities** | Merge, Split, Rotate, Delete Pages, Extract Pages, Watermark (Text), Number Pages | Always Local if $S \le 100\text{ MB}$, $P \le 500$ | Only if $S > 100\text{ MB}$ or device low memory | Never |
| **Security & Cryptography** | Protect PDF, Unlock PDF, Remove Permissions, Sign (PKCS#7 on-device key) | Always Local (keys never leave device) | Never for private passwords; only for server-managed signature verification | Never |
| **PDF Compression** | Compress PDF, Grayscale PDF, Flatten PDF | $S \le 25\text{ MB}$ AND $P \le 50$, Image-rich with standard color spaces | $S > 25\text{ MB}$ OR $P > 50$ OR multi-channel CMYK / DeviceN streams | Batch OCR/Descreening |
| **Text & Data Extraction** | Extract Text, Extract Images, PDF to Text | $P \le 100$ and native digital text streams exist | Scanned documents lacking text streams if user permits cloud processing | Hybrid fallback if Indic/CJK scripts detected |
| **Complex Conversion** | PDF to Word (DOCX), PDF to Excel (XLSX), PDF to PowerPoint (PPTX) | Basic single-column text fallback when offline | Standard multi-column documents with tabular data | Deep layout analysis, multi-column reading order, borderless table detection |
| **Optical Character Recognition** | OCR PDF, Scanned PDF to Searchable PDF | Latin script, $P \le 10$, using Google ML Kit on-device | Bulk scanning, $P > 10$, complex multilingual scripts | Complex scripts (Tamil, Hindi, Japanese, Arabic) & damaged document binarization |
| **AI Intelligence & RAG** | Chat with PDF, Document Summarizer, Signature Request Flow | Small documents ($<10\text{ pages}$) via local quantized SLM if available | Standard RAG pipeline with vector indexing | Embeddings generation, visual question answering, signature anchor auto-detection |

---

## 3. Tier Boundaries & Concrete Protocols

### 3.1 Client-to-Backend Contract (Node.js API)
- **Transport:** HTTP/2 over TLS 1.3 with mandatory certificate pinning in production.
- **Payload Format:** `multipart/form-data` for binary uploads with streaming chunked transfer encoding (`Transfer-Encoding: chunked`).
- **Authentication:** Dual-token JWT architecture (Short-lived 15-minute Access Token, 30-day cryptographically rotating Refresh Token).
- **Data Integrity:** SHA-256 checksums transmitted in headers (`X-Content-SHA256`) and verified pre- and post-processing.
- **Telemetry & Traceability:** Distributed tracing headers (`X-Request-ID`, `X-Correlation-ID`) propagated across Flutter, Node.js, and Python ML.

### 3.2 Backend-to-ML Engine Contract (FastAPI)
- **Transport:** Internal VPC HTTP/2 or high-speed Unix Domain Sockets / gRPC in containerized deployments.
- **Serialization:** Strict **Document Intermediate Representation (Document IR)** JSON payload specification.
- **Timeouts:** Hard deadline at $30\text{ seconds}$ per $50\text{ pages}$ with streaming partial page results for progress updates.
- **Idempotency:** Request caching based on Document Content Hash (`SHA-256(file_bytes) + options_hash`).

---

## 4. Latency, Memory, and Bandwidth Budget

To ensure a seamless user experience, operations are governed by strict engineering latency budgets:

```mermaid
gantt
    title Processing Latency Budgets (Target vs Maximum Allowable)
    dateFormat X
    axisFormat %s s

    section Local Compression (10 MB PDF)
    Target Execution :0, 2
    Max Allowable    :0, 5

    section Hybrid Conversion (PDF to Word, 20 Pages)
    Upload & Network Handshake :0, 2
    Node Ingestion & Validation :2, 3
    ML Layout Analysis & IR Gen :3, 7
    OpenXML Synthesis :7, 8
    Download to Device :8, 10

    section Local Fallback Conversion
    Device Text Extraction & Packaging :0, 3
```

| Pipeline Step | Latency Target | Latency Threshold (P95) | Memory Allocation Budget | Network Overhead Budget |
| :--- | :--- | :--- | :--- | :--- |
| **Local Compress** | $< 1.5\text{ s}$ | $3.5\text{ s}$ | $< 90\text{ MB}$ RAM | $0\text{ KB}$ (Zero network) |
| **Cloud Upload (10 MB)** | $< 1.8\text{ s}$ (4G/Wi-Fi) | $4.0\text{ s}$ | Streaming buffer ($< 5\text{ MB}$) | Exact file size + $1\text{ KB}$ headers |
| **ML Layout Analysis** | $< 120\text{ ms}$ / page | $250\text{ ms}$ / page | $< 1.2\text{ GB}$ VRAM (Server) | $0\text{ KB}$ (Internal VPC) |
| **OpenXML Generation** | $< 400\text{ ms}$ (20 pages) | $1.0\text{ s}$ | $< 64\text{ MB}$ Heap | $0\text{ KB}$ |
| **DOCX/XLSX Download** | $< 500\text{ ms}$ | $1.5\text{ s}$ | Streaming disk write | Generated binary size |

---

## 5. Storage Lifecycle and Security Isolation

Vertex Docs enforces a strict zero-leakage ephemeral storage lifecycle:
1. **Client Isolation:** All local documents reside in application sandboxed internal storage (`Context.getFilesDir()` on Android, inaccessible to other applications).
2. **Encrypted Vault:** Sensitive files in the private vault are encrypted at rest using AES-GCM-256 with keys stored in the Android Keystore.
3. **Backend Ephemeral Ingestion:** Incoming files for conversion/compression are written to an isolated, non-executable temporary volume (`/tmp/vertex-proc/<uuid>`).
4. **Automatic Garbage Collection:** A high-precision cleanup hook triggers on `res.on('finish')`, `res.on('close')`, and through a background sweeper daemon running every 15 minutes to guarantee that zero orphan files persist longer than 15 minutes.
5. **Private S3 Storage:** Persisted documents are stored in private S3 buckets with Server-Side Encryption (`SSE-KMS`), short-lived pre-signed URLs (maximum 15-minute validity), and strict tenant row-level access control enforced via PostgreSQL Prisma queries.
